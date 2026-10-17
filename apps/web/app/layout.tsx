import type { Metadata } from "next";
import { Inter, Cinzel, Cinzel_Decorative, Fredoka } from "next/font/google";
import "./globals.css";
import { QueryProvider } from "@/components/QueryProvider";
import { I18nClientProvider } from "@/components/I18nClientProvider";
import { MusicController } from "@/components/game/MusicController";

const inter = Inter({ subsets: ["latin"], variable: "--font-inter" });
const cinzel = Cinzel({ subsets: ["latin"], variable: "--font-cinzel" });
const cinzelDecorative = Cinzel_Decorative({ subsets: ["latin"], weight: ["400", "700", "900"], variable: "--font-cinzel-decorative" });
const fredoka = Fredoka({ subsets: ["latin"], weight: ["400", "500", "600", "700"], variable: "--font-fredoka" });

export const metadata: Metadata = {
  title: "Conquest of Etheria",
  description: "Build your empire, forge alliances, conquer the world.",
  manifest: "/manifest.json",
  icons: {
    icon: "/favicon-32.png",
    shortcut: "/favicon-32.png",
    apple: "/favicon-192.png",
  },
  appleWebApp: {
    capable: true,
    statusBarStyle: "black-translucent",
    title: "Etheria",
  },
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="en"
      className={`${inter.variable} ${cinzel.variable} ${cinzelDecorative.variable} ${fredoka.variable}`}
    >
      <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, user-scalable=no, viewport-fit=cover" />
        <link rel="preconnect" href="https://conquestofetheria.com" />
        <link rel="dns-prefetch" href="https://conquestofetheria.com" />
      </head>
      <body
        className={`${inter.className} antialiased`}
        style={{ backgroundColor: "#fafaf9", color: "#1c1917" }}
      >
        <QueryProvider>
          <I18nClientProvider>
            <MusicController />
            {children}
          </I18nClientProvider>
        </QueryProvider>
      </body>
    </html>
  );
}
