"use client";

import { useEffect, useMemo, useState, useCallback } from "react";
import { matecito } from "@/lib/matecitoClient";
import type { HeraldryConfig } from "@etheria/shared";
import { normalizeHeraldry } from "@etheria/shared";
import { useHeraldryStore } from "@/stores/heraldryStore";

interface AuthUser {
  id: string;
  email?: string;
  name?: string;
  avatar?: string | null;
  heraldry?: HeraldryConfig | null;
}

async function apiFetch(path: string, options?: RequestInit) {
  return fetch(`/api${path}`, {
    ...options,
    credentials: "include",
    cache: "no-store",
    headers: { "Content-Type": "application/json", ...(options?.headers ?? {}) },
  });
}

function extractErrorMessage(data: any, fallback: string): string {
  const err = data?.error;
  if (!err) return data?.message ?? fallback;
  if (typeof err === "string") return err;
  // Zod validation error from Hono: { issues: [...], name: "ZodError" }
  if (Array.isArray(err?.issues)) return err.issues.map((i: any) => i.message).join(", ");
  if (typeof err?.message === "string") return err.message;
  return fallback;
}

const IS_DEV = process.env.NODE_ENV === "development";
const DEV_AUTO_LOGIN = IS_DEV && process.env.NEXT_PUBLIC_DEV_AUTO_LOGIN === "true";
const DEV_EMAIL = IS_DEV ? (process.env.NEXT_PUBLIC_DEV_EMAIL ?? "") : "";
const DEV_PASSWORD = IS_DEV ? (process.env.NEXT_PUBLIC_DEV_PASSWORD ?? "") : "";

async function devAutoLogin(applyUser: (u: AuthUser | null) => void) {
  if (!DEV_EMAIL || !DEV_PASSWORD) return;
  try {
    let res = await apiFetch("/auth/login", {
      method: "POST",
      body: JSON.stringify({ email: DEV_EMAIL, password: DEV_PASSWORD, remember: true }),
    });
    if (!res.ok) {
      await apiFetch("/auth/register", {
        method: "POST",
        body: JSON.stringify({ email: DEV_EMAIL, password: DEV_PASSWORD, name: "Dev Player", remember: true }),
      }).catch(() => {});
      res = await apiFetch("/auth/login", {
        method: "POST",
        body: JSON.stringify({ email: DEV_EMAIL, password: DEV_PASSWORD, remember: true }),
      });
    }
    if (res.ok) {
      const data = await res.json().catch(() => ({}));
      if (data?.user) applyUser(data.user);
    }
  } catch (e) {
    console.warn("[dev] auto-login failed:", e);
  }
}

export interface BanInfo {
  reason: string | null;
  bannedUntil: string | null;
}

export function useMatecitoAuth() {
  const [ready, setReady] = useState(false);
  const [user, setUser] = useState<AuthUser | null>(null);
  const [banInfo, setBanInfo] = useState<BanInfo | null>(null);

  const applyUser = useCallback((u: AuthUser | null) => {
    setUser(u);
    matecito.auth._set(u ? u.id : null, u);
    useHeraldryStore.getState().setPlayerHeraldry(u ? normalizeHeraldry(u.heraldry, u.id) : null);
  }, []);

  useEffect(() => {
    apiFetch(`/auth/me?_t=${Date.now()}`)
      .then(async (r) => {
        if (r.status === 403) {
          const data = await r.json().catch(() => ({}));
          if (data?.error === "banned") setBanInfo({ reason: data.reason ?? null, bannedUntil: data.bannedUntil ?? null });
          return null;
        }
        return r.ok ? r.json() : null;
      })
      .then(async (data) => {
        if (data?.user) {
          applyUser(data.user);
        } else if (DEV_AUTO_LOGIN) {
          await devAutoLogin(applyUser);
        }
      })
      .catch(() => {})
      .finally(() => setReady(true));
  }, [applyUser]);

  return useMemo(
    () => ({
      ready,
      user,
      banInfo,
      token: user ? user.id : null,
      isLoggedIn: !!user,
      signUp: async (email: string, password: string, extra?: { name?: string; username?: string }) => {
        const res = await apiFetch("/auth/register", {
          method: "POST",
          body: JSON.stringify({ email, password, name: extra?.name, remember: true }),
        });
        const data = await res.json().catch(() => ({}));
        if (!res.ok) return { data: null, error: { message: extractErrorMessage(data, "Registration failed") } };
        applyUser(data.user);
        return { data, error: null };
      },
      signIn: async (email: string, password: string) => {
        const res = await apiFetch("/auth/login", {
          method: "POST",
          body: JSON.stringify({ email, password, remember: true }),
        });
        const data = await res.json().catch(() => ({}));
        if (res.status === 403 && data?.error === "banned") {
          setBanInfo({ reason: data.reason ?? null, bannedUntil: data.bannedUntil ?? null });
          return { data: null, error: { message: "banned", banInfo: { reason: data.reason, bannedUntil: data.bannedUntil } } };
        }
        if (!res.ok) return { data: null, error: { message: extractErrorMessage(data, "Login failed") } };
        setBanInfo(null);
        applyUser(data.user);
        return { data, error: null };
      },
      signOut: async () => {
        await apiFetch("/auth/logout", { method: "POST" }).catch(() => {});
        applyUser(null);
        setBanInfo(null);
        return { error: null };
      },
    }),
    [ready, user, banInfo, applyUser]
  );
}
