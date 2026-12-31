import type { NextConfig } from "next";

// Le site reste à l'essai, invisible des moteurs de recherche, tant que
// SITE_PUBLIC=true n'est pas défini dans Vercel (à suivre d'un redéploiement).
const isPublic = process.env.SITE_PUBLIC === "true";

const nextConfig: NextConfig = {
  poweredByHeader: false,
  outputFileTracingRoot: __dirname,
  turbopack: {
    // Le dépôt contient aussi l'ancien site, avec ses propres dépendances.
    root: __dirname,
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
  async headers() {
    return [
      // Une semaine : un enregistrement refait remplace l'ancien sans changer de nom.
      { source: "/audio/:path*", headers: [{ key: "Cache-Control", value: "public, max-age=604800" }] },
      {
        source: "/:path*",
        headers: [
          { key: "X-Content-Type-Options", value: "nosniff" },
          { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
          { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" },
          // Le micro sert à se réécouter dans les exercices oraux. Rien n'est envoyé.
          { key: "Permissions-Policy", value: "camera=(), geolocation=(), microphone=(self)" },
          ...(isPublic ? [] : [{ key: "X-Robots-Tag", value: "noindex, nofollow" }]),
        ],
      },
    ];
  },
};

export default nextConfig;
