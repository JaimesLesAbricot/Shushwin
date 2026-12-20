# WinOptimize

Script d'optimisation de Windows 11 par profils, avec simulation, sauvegarde et annulation.
Pensé pour le jeu sous FACEIT : rien ne touche à TPM, Secure Boot, VBS, HVCI ni IOMMU.

## Installer sur un PC

Le dépôt est privé : l'installation passe par GitHub CLI (`gh`) et un compte qui a accès au dépôt.
Dans une console PowerShell ordinaire (pas besoin d'admin), coller cette ligne :

```powershell
winget install --id GitHub.cli -e --source winget --accept-source-agreements --accept-package-agreements; $env:Path += ";$env:ProgramFiles\GitHub CLI"; gh auth status *>$null; if ($LASTEXITCODE -ne 0) { gh auth login --hostname github.com --git-protocol https --web }; $f = "$env:TEMP\WinOptimize-install.ps1"; Invoke-WebRequest -UseBasicParsing "https://api.github.com/repos/JaimesLesAbricot/WinOptimize/contents/install.ps1" -Headers @{ Authorization = "Bearer $(gh auth token)"; Accept = 'application/vnd.github.raw' } -OutFile $f; powershell -NoProfile -ExecutionPolicy Bypass -File $f
```

Ce qu'elle fait : installe GitHub CLI si besoin (Windows peut demander l'accord administrateur),
ouvre la connexion GitHub dans le navigateur si tu n'es pas connecté, puis lance `install.ps1`, qui :

- télécharge la dernière version dans `%LOCALAPPDATA%\WinOptimize` ;
- crée le raccourci **WinOptimize** sur le Bureau et ouvre le menu.

**Mettre à jour** : double-clic sur `Update.cmd` dans `%LOCALAPPDATA%\WinOptimize` (ou relancer la
ligne ci-dessus). Le dossier `backups\` (sauvegardes et annulations) est conservé. Sur une copie de
développement (dossier cloné avec git), l'installateur refuse : utiliser `git pull`.

## Lancer

Double-clic sur le raccourci du Bureau ou sur `WinOptimize.cmd` (passe outre la stratégie
d'exécution de Windows pour ce lancement seulement). Depuis une console PowerShell :
`powershell -ExecutionPolicy Bypass -File .\Start.ps1`, ou `.\Start.ps1` si les scripts sont autorisés.

Le menu tourne dans une console PowerShell ordinaire, sans droits administrateur : analyse, bilan,
simulation et rapport s'y font. Pour appliquer ou annuler, Windows demande l'accord administrateur et
l'opération s'ouvre dans une fenêtre à part ; le menu reprend ensuite. En ligne de commande, une
application se relance seule en administrateur. Sous PowerShell 7, le script se relance sous 5.1.

## Le menu

L'accueil résume le PC, l'état des exigences FACEIT (en vert ou en rouge) et la dernière application.

- **1 Prudent / 2 Complet** : le PC est d'abord analysé, puis un bilan montre ce qui est en place,
  ce qui reste à faire et ce qui ne concerne pas ce PC. `A` applique seulement ce qui reste,
  `S` simule pour voir chaque changement.
- **3 Choix libre** : les 100 réglages par module, avec leur état et leur profil. On coche des
  numéros (`1,3` ou `2-5`, `T` pour tout ce qui reste), la sélection est gardée d'un module à
  l'autre, puis `V` ouvre le même bilan. Les réglages hors profil (PERF-11, UI-10, CLEAN-04) sont là.
- **4 Rapport**, **5 Applications** (winget), **6 Annuler** (liste des applications avec date,
  nombre de modifications et réglages concernés), **7 Sauvegardes** (ouvre le dossier).
- **V Vérifier** : analyse l'état de tes optimisations (lecture seule, sans admin) et les classe :
  en place, **défaits** (en place lors d'une vérification précédente, plus maintenant : mise à jour
  de Windows, logiciel, changement manuel) et pas encore appliqués. `D` réapplique les défaits,
  `T` tout ce qui reste. La première vérification enregistre la référence (`backups\verification.json`) ;
  le nettoyage et les réglages annulés ne sont pas vérifiés. Aucune tâche planifiée : tu la lances quand tu veux.

- **W Widgets (gpedit)** (seulement tant que ce n'est pas fait) : démarche pas à pas pour désactiver la
  stratégie « Autoriser les widgets » dans gpedit.msc, que Windows interdit aux scripts (UCPD). O ouvre
  gpedit en admin, R revérifie.
- **A Passer en admin** (seulement si le menu tourne sans droits) : rouvre le menu dans une fenêtre
  administrateur ; tout se lit (TPM, bcdedit, état des SSD) et les applications ne redemandent plus l'accord.

Une touche suffit dans les menus ; Échap revient en arrière.

## Ligne de commande

```powershell
.\Start.ps1 -Profil Complet -DryRun            # simulation, rien n'est modifié
.\Start.ps1 -Profil Complet -Module PRIV       # applique un seul module
.\Start.ps1 -Id PERF-11 -DryRun                # réglage hors profil (MPO)
.\Start.ps1 -Report                            # garde-fous FACEIT, pilotes, BIOS, stabilité, SSD, réseau
.\Start.ps1 -Apps -AppCategory Jeu             # applis winget d'une catégorie
.\Start.ps1 -Rollback .\backups\<dossier>      # annule une exécution
.\Start.ps1 -Check                             # vérification en console (comme V dans le menu)
```

Autres options : `-Yes` (sans questions),
`-NoRestorePoint`, `-NoDefaultUser` (ne pas toucher au profil des nouveaux comptes).

## Sécurité

- Avant chaque modification, l'état réel est enregistré dans `backups\<date>-application\state.json`.
- `Rollback.ps1` dans ce dossier remet tout dans l'état d'origine (les applis supprimées
  sont réenregistrées si possible, sinon le lien du Store est donné).
- Point de restauration système et export `.reg` des clés touchées avant chaque application.
- Les garde-fous refusent de toucher aux services, paquets et clés listés dans `core\Common.ps1`
  (VBS, HVCI, Secure Boot, FACEIT, Windows Update, Store...), même si un JSON est modifié.

## Structure

- `Start.ps1` : paramètres, relance admin, exécutions
- `core\Menu.ps1` : écrans du menu interactif ; `core\Style.ps1` : couleurs 24 bits, dégradés, cadres
- `core\` (autres) : moteur, détection, garde-fous, réglages scriptés
- `catalog\*.json` : un fichier par module, un objet par réglage (`note` facultative, affichée dans le bilan)
- `profiles\` : Prudent (verts) et Complet (verts + orange validés)
- `apps\winget.json` : applications à installer
- `backups\` : journaux, états sauvegardés, scripts d'annulation (propres à chaque PC, hors du dépôt)
- `install.ps1`, `Update.cmd` : installation et mise à jour depuis GitHub

Les fichiers `.ps1` doivent rester en UTF-8 avec BOM (accents sous PowerShell 5.1) ; `.gitattributes`
fait garder à git tous les fichiers octet pour octet.

## Licence

MIT, voir `LICENSE`.
