import type { Metadata, Viewport } from "next";
import { Bricolage_Grotesque, Source_Sans_3 } from "next/font/google";
import { cookies } from "next/headers";
import { parseTheme, THEME_COOKIE } from "@/modules/profile/theme";
import "./globals.css";

const heading = Bricolage_Grotesque({ variable: "--font-heading", subsets: ["latin", "latin-ext"] });
// Source Sans 3 contient les signes phonétiques (API) des fiches de vocabulaire.
const body = Source_Sans_3({ variable: "--font-body", subsets: ["latin", "latin-ext"] });

export const metadata: Metadata = {
  title: { default: "Oz Vocab", template: "%s · Oz Vocab" },
  description: "Apprends les mots utiles de l'anglais, retiens-les et sers-t'en pour de vrai.",
  appleWebApp: { capable: true, title: "Oz Vocab" },
};

export const viewport: Viewport = {
  viewportFit: "cover",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#f3f6f1" },
    { media: "(prefers-color-scheme: dark)", color: "#0c1613" },
  ],
};

export default async function RootLayout({ children }: LayoutProps<"/">) {
  const theme = parseTheme((await cookies()).get(THEME_COOKIE)?.value);
  return (
    <html
      lang="fr"
      data-theme={theme}
      suppressHydrationWarning
      className={`${heading.variable} ${body.variable} antialiased`}
    >
      <body className="min-h-dvh font-sans text-[1.0625rem] leading-relaxed">
        {process.env.VERCEL_ENV === "preview" && <PreviewNotice />}
        {children}
      </body>
    </html>
  );
}

/** Sur un aperçu Vercel. */
function PreviewNotice() {
  return (
    <p className="bg-accent px-5 py-2 text-center text-base text-[#10231d]">
      Version d&apos;essai : ces nouveautés ne sont pas sur le site officiel.
    </p>
  );
}
