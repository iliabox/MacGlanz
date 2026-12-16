# Confidentialité : nous ne collectons rien

MacGlanz ne contient **aucun SDK d'analyse, aucune télémétrie, aucun compte et n'effectue de lui-même aucun appel réseau** ni dans l'application ni dans la CLI. Il fonctionne entièrement hors ligne. Vos résultats d'analyse, votre historique et votre journal d'audit restent sur votre Mac, dans le dossier Application Support de votre utilisateur, et ne sont jamais envoyés ailleurs.

Les seules requêtes réseau effectuées par le projet sont : la vérification facultative des mises à jour — uniquement lorsque vous la lancez vous-même, MacGlanz lit seulement, en HTTPS, les flux de mise à jour que les apps installées indiquent dans leur propre Info.plist, et ne télécharge ni n'installe rien — et — si vous le choisissez — la connexion du serveur local `macglanz-mcp` à votre propre assistant IA sur votre propre machine. Aucune des deux ne téléverse vos fichiers.

Ce site ne charge aucun traceur, aucune police et aucun script de tiers.

Questions : glanz@aistra.dev — voir [le dépôt](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov — [GPL-3.0-only](https://github.com/iliabox/MacGlanz/blob/main/LICENSE)
