import {
  BookOpenText,
  ChartNoAxesColumn,
  Dumbbell,
  LayoutDashboard,
  Library,
  MessagesSquare,
  Repeat,
  UserRound,
} from "lucide-react";

export const NAV_ITEMS = [
  { href: "/dashboard", label: "Accueil", icon: LayoutDashboard },
  { href: "/vocabulary", label: "Vocabulaire", icon: Library },
  { href: "/review", label: "Réviser", icon: Repeat },
  { href: "/tutor", label: "Prof IA", icon: MessagesSquare },
  { href: "/grammar", label: "Grammaire", icon: BookOpenText },
  { href: "/practice", label: "Pratique", icon: Dumbbell },
  { href: "/progress", label: "Progrès", icon: ChartNoAxesColumn },
  { href: "/profile", label: "Profil", icon: UserRound },
] as const;

/** Sur téléphone : quatre sections en bas de l'écran, les autres dans « Plus ». */
export const MOBILE_PRIMARY_COUNT = 4;
