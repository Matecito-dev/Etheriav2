package com.etheria.session;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.Key;
import java.security.KeyStore;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/** Platform adapter for keeping the server-issued Etheria cookie under Android Keystore. */
public final class EtheriaSecureSessionStore {
    private static final String KEY_ALIAS = "etheria.session.cookie.v2";
    private static final String PREFS_NAME = "etheria_secure_session_v2";
    private static final String COOKIE_KEY = "encrypted_cookie";
    private static final String AAD = "com.etheria.session.cookie.v2";
    private static final int GCM_TAG_BITS = 128;
    private static final int IV_LENGTH_BYTES = 12;

    private EtheriaSecureSessionStore() { }

    public static synchronized String load(Context context) {
        if (context == null) return "";
        String encoded = preferences(context).getString(COOKIE_KEY, "");
        if (encoded == null || encoded.isEmpty()) return "";

        try {
            byte[] payload = Base64.decode(encoded, Base64.NO_WRAP);
            if (payload.length <= IV_LENGTH_BYTES) {
                clear(context);
                return "";
            }

            byte[] iv = new byte[IV_LENGTH_BYTES];
            byte[] ciphertext = new byte[payload.length - IV_LENGTH_BYTES];
            System.arraycopy(payload, 0, iv, 0, IV_LENGTH_BYTES);
            System.arraycopy(payload, IV_LENGTH_BYTES, ciphertext, 0, ciphertext.length);

            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), new GCMParameterSpec(GCM_TAG_BITS, iv));
            cipher.updateAAD(AAD.getBytes(StandardCharsets.UTF_8));
            return new String(cipher.doFinal(ciphertext), StandardCharsets.UTF_8);
        } catch (Exception exception) {
            // A deleted/invalidated Keystore key makes the ciphertext unusable. Remove it and
            // let the normal auth bootstrap request a fresh session instead of crashing startup.
            clear(context);
            return "";
        }
    }

    public static synchronized boolean save(Context context, String cookie) {
        if (context == null || cookie == null || cookie.trim().isEmpty()) return false;
        try {
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey());
            cipher.updateAAD(AAD.getBytes(StandardCharsets.UTF_8));
            byte[] encrypted = cipher.doFinal(cookie.getBytes(StandardCharsets.UTF_8));
            byte[] iv = cipher.getIV();
            if (iv == null || iv.length != IV_LENGTH_BYTES) return false;

            ByteBuffer payload = ByteBuffer.allocate(iv.length + encrypted.length);
            payload.put(iv);
            payload.put(encrypted);
            String encoded = Base64.encodeToString(payload.array(), Base64.NO_WRAP);
            return preferences(context).edit().putString(COOKIE_KEY, encoded).commit();
        } catch (Exception exception) {
            return false;
        }
    }

    public static synchronized void clear(Context context) {
        if (context != null) preferences(context).edit().remove(COOKIE_KEY).commit();
    }

    private static SharedPreferences preferences(Context context) {
        return context.getApplicationContext().getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
    }

    private static Key getOrCreateKey() throws Exception {
        KeyStore keyStore = KeyStore.getInstance("AndroidKeyStore");
        keyStore.load(null);
        Key existing = keyStore.getKey(KEY_ALIAS, null);
        if (existing != null) return existing;

        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        generator.init(new KeyGenParameterSpec.Builder(KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .setKeySize(256)
                .build());
        SecretKey created = generator.generateKey();
        if (created == null) throw new IllegalStateException("Android Keystore did not create an AES key");
        return created;
    }
}
