# Politique de confidentialité

Cette politique s’applique à MacGlanz, par Ilia Bulychov, en téléchargement direct comme en édition Mac App Store.

## Nous ne collectons rien

MacGlanz n’a **ni analyse d’audience, ni télémétrie, ni compte, ni publicité** et n’établit **aucune connexion réseau**. Rien sur vous ou vos fichiers n’est envoyé à nous ni à personne. Si vous avez activé dans Réglages Système de macOS le partage avec les développeurs, Apple peut transmettre au développeur des rapports de plantage ; c’est Apple qui les collecte, pas l’app.

## Ce qui est conservé sur votre Mac, et combien de temps

| Quoi | Fichier ou dossier | Durée |
|---|---|---|
| Historique des nettoyages : chemins, tailles et emplacement dans la Corbeille, pour annuler | `history.json` | 90 jours ; les nettoyages plus anciens sont supprimés au nettoyage suivant |
| Journal d’activité : analyses, nettoyages, annulations, changements de réglages et autres actions, avec les chemins des fichiers le cas échéant | `audit.jsonl` | 90 jours ; les entrées plus anciennes sont supprimées au démarrage de l’app |
| Instantanés du disque après une analyse intelligente pour l’écran « Modifications » : chemins et tailles d’au plus 100 000 plus gros fichiers | `snapshots/` | Les deux plus récents, le dernier de chaque jour pendant 30 jours, puis un par semaine pendant 12 semaines |
| Exclusions : les chemins que vous avez exclus | `ignore.json` | Jusqu’à ce que vous les retiriez dans les réglages |
| Réglages, comme la langue et la planification | préférences | Jusqu’à ce que vous les supprimiez |

## Édition Mac App Store

Tout ce qui précède se trouve dans le conteneur de l’app : `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Application Support/dev.aistra.macglanz/`, les réglages dans `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Preferences/`.

L’app ne lit que son conteneur et les dossiers que vous choisissez. Pour chaque dossier choisi, elle conserve son nom et un signet à portée de sécurité (`folder-grants.json`), pour que le choix survive à un redémarrage. Retirez un dossier dans Réglages → Dossiers et le signet est supprimé.

Pour tout supprimer : quittez l’app, placez-la dans la Corbeille, puis supprimez `~/Library/Containers/dev.aistra.macglanz.mas/` (dans le Finder : Aller → Aller au dossier).

## Téléchargement direct

Les fichiers ci-dessus sont dans `~/Library/Application Support/dev.aistra.macglanz/`, les réglages dans `~/Library/Preferences/dev.aistra.macglanz.plist`.

| Quoi | Fichier ou dossier | Durée |
|---|---|---|
| Rapports d’analyse enregistrés par `macglanz-cli` et `macglanz-mcp` | `reports/` | 90 jours ; les plus anciens sont supprimés quand un nouveau est enregistré |
| Demandes d’assistants IA, vos réponses et les règles autorisées | `mcp-pending.json`, `mcp-decisions.json`, `agent-policies.json` | Une demande jusqu’à sa réponse ou son remplacement ; les 100 dernières réponses ; les règles jusqu’à leur révocation |

L’accès complet au disque est facultatif. Il permet à l’app de lire les caches et les journaux ; vous pouvez le désactiver dans Réglages Système → Confidentialité et sécurité → Accès complet au disque. MacGlanz lit aussi les données des navigateurs et la liste des autorisations des apps de votre Mac pour les afficher ; tout reste sur votre Mac.

### Pour tout supprimer

1. Désactivez dans les réglages le lancement de l’agent de la barre des menus à la connexion. Si vous avez créé une planification avec l’outil en ligne de commande, exécutez `macglanz-cli schedule remove`.
2. Quittez MacGlanz et placez-le dans la Corbeille.
3. Supprimez le dossier `~/Library/Application Support/dev.aistra.macglanz/` et le fichier `~/Library/Preferences/dev.aistra.macglanz.plist`.
4. Retirez MacGlanz de l’accès complet au disque dans Réglages Système.

## En dehors de l’app

Les fichiers placés dans la Corbeille y restent jusqu’à ce qu’elle soit vidée. Les rapports exportés restent là où vous les avez enregistrés. Les liens vers cette politique, vers GitHub et, dans le téléchargement direct uniquement, vers Buy Me a Coffee s’ouvrent dans votre navigateur quand vous cliquez ; ces sites ont leurs propres politiques de confidentialité.

Questions : support@macglanz.com — [GitHub](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov
