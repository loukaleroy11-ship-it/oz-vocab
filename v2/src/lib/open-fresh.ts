/**
 * Ouvre une page en rechargeant tout, après un changement de session : rien de
 * ce qui était gardé en mémoire pour le compte précédent ne peut réapparaître.
 */
export function openFresh(path: string) {
  window.location.assign(path);
}
