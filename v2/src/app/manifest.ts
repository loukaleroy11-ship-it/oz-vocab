import type { MetadataRoute } from "next";

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "Oz Vocab",
    short_name: "Oz Vocab",
    description: "Apprends les mots utiles de l'anglais, retiens-les et sers-t'en pour de vrai.",
    lang: "fr",
    start_url: "/dashboard",
    display: "standalone",
    background_color: "#f3f6f1",
    theme_color: "#0b5a46",
    icons: [
      { src: "/icons/icon-192.png", sizes: "192x192", type: "image/png" },
      { src: "/icons/icon-512.png", sizes: "512x512", type: "image/png" },
      { src: "/icons/icon-maskable-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
    ],
  };
}
