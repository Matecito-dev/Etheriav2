"use client";

import { type ReactNode } from "react";
import { ModalBase } from "@/components/ui/ModalBase";

export interface ModalProps {
  isOpen: boolean;
  onClose: () => void;
  title?: string;
  subtitle?: string;
  /** @deprecated Kept for compatibility; all dialogs now share the same theme. */
  headerGradient?: string;
  headerIcon?: ReactNode;
  size?: "xs" | "sm" | "md" | "lg";
  children: ReactNode;
  footer?: ReactNode;
  closeOnBackdrop?: boolean;
  contentClass?: string;
}

/** Compatibility API. The actual shell and interaction behavior live in ModalBase. */
export function Modal({
  isOpen,
  onClose,
  title,
  subtitle,
  headerIcon,
  size = "sm",
  children,
  footer,
  closeOnBackdrop = true,
  contentClass = "",
}: ModalProps) {
  return (
    <ModalBase
      isOpen={isOpen}
      onClose={onClose}
      title={title}
      subtitle={subtitle}
      headerIcon={headerIcon}
      size={size}
      footer={footer}
      closeOnBackdrop={closeOnBackdrop}
      contentClass={contentClass}
    >
      {children}
    </ModalBase>
  );
}
