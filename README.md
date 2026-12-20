<div align="center">

# ⚡ WinOptimize

**Optimisation de Windows 11 par profils : simulée, sauvegardée, annulable.**
Pensée pour le jeu compétitif sous FACEIT, sans jamais toucher à ce que l'anti-triche exige.

![Windows 11](https://img.shields.io/badge/Windows-11-0078D4?style=for-the-badge&logo=windows11&logoColor=white)
![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-5391FE?style=for-the-badge&logo=powershell&logoColor=white)
![FACEIT compatible](https://img.shields.io/badge/FACEIT-compatible-FF5500?style=for-the-badge&logo=faceit&logoColor=white)
![Licence MIT](https://img.shields.io/badge/licence-MIT-2EA44F?style=for-the-badge)

[Installer](#installation) · [Le menu](#menu) · [Ce qui est optimisé](#reglages) · [Sécurité](#securite) · [Ligne de commande](#cli)

</div>

---

## ✨ En bref

|  |  |
|---|---|
| 🔍 **Analyse d'abord** | Chaque écran lit l'état réel du PC et n'applique que ce qui reste à faire. |
| 🧪 **Simulation** | Voir chaque changement avant de l'appliquer, sans rien modifier. |
| 💾 **Sauvegarde et annulation** | État d'origine enregistré, export `.reg`, point de restauration, `Rollback.ps1` par application. |
| 🛡️ **Garde-fous FACEIT** | TPM 2.0, Secure Boot, VBS, HVCI et IOMMU sont protégés, même si un fichier du catalogue est modifié. |
| ✅ **Vérification à la demande** | Repère les réglages que Windows a défaits après une mise à jour. Aucune tâche planifiée. |
| 🔄 **Mise à jour en un clic** | `Update.cmd` récupère la dernière version en gardant les sauvegardes. |

---

<a id="installation"></a>

## 📦 Installation

> [!NOTE]
> Le dépôt est **privé** : l'installation passe par GitHub CLI (`gh`) et un compte GitHub qui a accès au dépôt.

Dans une console **PowerShell** ordinaire (pas besoin d'admin), colle cette ligne :

```powershell
winget install --id GitHub.cli -e --source winget --accept-source-agreements --accept-package-agreements; $env:Path += ";$env:ProgramFiles\GitHub CLI"; gh auth status *>$null; if ($LASTEXITCODE -ne 0) { gh auth login --hostname github.com --git-protocol https --web }; $f = "$env:TEMP\WinOptimize-install.ps1"; Invoke-WebRequest -UseBasicParsing "https://api.github.com/repos/JaimesLesAbricot/WinOptimize/contents/install.ps1" -Headers @{ Authorization = "Bearer $(gh auth token)"; Accept = 'application/vnd.github.raw' } -OutFile $f; powershell -NoProfile -ExecutionPolicy Bypass -File $f
```

| Étape | Ce qui se passe |
|:---:|---|
| 1 | Installe GitHub CLI s'il manque (Windows peut demander l'accord administrateur). |
| 2 | Si tu n'es pas connecté : un code `XXXX-XXXX` s'affiche dans la console, le navigateur s'ouvre, colle le code et valide. |
| 3 | Télécharge la dernière version dans `%LOCALAPPDATA%\WinOptimize`. |
| 4 | Crée le raccourci **WinOptimize** sur le Bureau et ouvre le menu. |

### 🔄 Mettre à jour

Double-clic sur **`Update.cmd`** dans `%LOCALAPPDATA%\WinOptimize` (ou relancer la ligne ci-dessus).
Le dossier `backups\` est conservé, tes annulations restent possibles.

> [!TIP]
> Sur une copie de développement (dossier cloné avec git), l'installateur refuse de l'écraser : utilise `git pull`.

---

## 🚀 Lancer

Double-clic sur le raccourci du Bureau ou sur **`WinOptimize.cmd`** : il passe outre la stratégie d'exécution de Windows pour ce lancement seulement.

Le menu tourne **sans droits administrateur** : analyse, bilan, simulation et rapport s'y font.
Pour appliquer ou annuler, Windows demande l'accord administrateur et l'opération s'ouvre dans une fenêtre à part. Sous PowerShell 7, le script se relance tout seul sous 5.1.

---

<a id="menu"></a>

## 🎛️ Le menu

L'accueil résume le PC, l'état des exigences FACEIT (en vert ou en rouge), la dernière application et la dernière vérification.

| Touche | Action | Détail |
|:---:|---|---|
| `1` | **Profil Prudent** | Réglages verts uniquement, sans effet de bord connu, pour n'importe quel PC. |
| `2` | **Profil Complet** | Verts et orange validés, pensé pour un PC de jeu et de dev. |
| `3` | **Choix libre** | Tous les réglages par module. On coche `1,3` ou `2-5`, `T` pour tout ce qui reste. |
| `V` | **Vérifier** | En place, **défaits** par Windows, pas encore appliqués. `D` réapplique les défaits. |
| `4` | **Rapport** | Garde-fous, pilotes, BIOS, stabilité sur 30 jours, SSD, réseau, conseils CS2. |
| `5` | **Applications** | Installation de logiciels avec winget. |
| `6` | **Annuler** | Revenir sur une application précédente, avec date et réglages concernés. |
| `7` | **Sauvegardes** | Ouvre le dossier des journaux. |
| `W` | **Widgets (gpedit)** | Démarche pas à pas pour la seule étape manuelle (affiché tant qu'elle n'est pas faite). |
| `A` | **Passer en admin** | Rouvre le menu en administrateur : tout se lit, plus d'accord à chaque application. |

Dans un profil, le bilan montre ce qui est en place et ce qui reste : `A` applique, `S` simule. Une touche suffit partout, `Échap` revient en arrière.

---

<a id="reglages"></a>

## 🧩 Ce qui est optimisé

102 réglages répartis en 13 modules. 🟢 **vert** : sans risque connu · 🟠 **orange** : contrepartie à connaître, expliquée dans le bilan.

| Module | Contenu | 🟢 | 🟠 |
|---|---|:---:|:---:|
| `PRIV` | Vie privée et télémétrie | 12 | 3 |
| `IA` | IA, pubs et suggestions (Copilot, Recall, Widgets…) | 11 | 1 |
| `APP` | Applis préinstallées, Xbox, Edge et OneDrive | 5 | 4 |
| `SVC` | Services et tâches planifiées | 10 | 1 |
| `WU` | Windows Update | 4 | 2 |
| `PERF` | Performance et jeu | 16 | 2 |
| `UI` | Interface et Explorateur | 12 | – |
| `NET` | Réseau (économie d'énergie, DNS chiffré) | 4 | – |
| `CLEAN` | Nettoyage disque | 3 | 1 |
| `DRV` | Pilotes et BIOS (rapports) | 4 | – |
| `TIER` | Logiciels tiers | 3 | – |
| `TEL` | Télémétrie de Firefox, Office et VS Code | 3 | – |
| `SEC` | Sécurité | 1 | – |

> [!IMPORTANT]
> **Jamais touché** : VBS, HVCI, hyperviseur, Secure Boot, TPM, DEP, service FACEIT, Windows Update, BITS, Microsoft Store et Defender (aucune exclusion).

---

<a id="securite"></a>

## 🛡️ Sécurité

- 📝 Avant chaque modification, l'état réel est enregistré dans `backups\<date>-application\state.json`.
- ↩️ `Rollback.ps1` dans ce dossier remet tout dans l'état d'origine (les applis supprimées sont réenregistrées si possible, sinon le lien du Store est donné).
- 🧷 Point de restauration système et export `.reg` des clés touchées avant chaque application.
- 🚫 Les garde-fous de `core\Common.ps1` refusent de toucher aux services, paquets et clés protégés, même si un JSON du catalogue est modifié.

---

<a id="cli"></a>

## 💻 Ligne de commande

```powershell
.\Start.ps1 -Profil Complet -DryRun            # simulation, rien n'est modifié
.\Start.ps1 -Profil Complet -Module PRIV       # applique un seul module
.\Start.ps1 -Id PERF-11 -DryRun                # réglage hors profil (MPO)
.\Start.ps1 -Report                            # garde-fous FACEIT, pilotes, BIOS, stabilité, SSD, réseau
.\Start.ps1 -Apps -AppCategory Jeu             # applis winget d'une catégorie
.\Start.ps1 -Rollback .\backups\<dossier>      # annule une exécution
.\Start.ps1 -Check                             # vérification en console (comme V dans le menu)
```

<details>
<summary>Autres options</summary>

| Option | Effet |
|---|---|
| `-Yes` | Aucune question. |
| `-NoRestorePoint` | Pas de point de restauration. |
| `-NoDefaultUser` | Ne touche pas au profil des nouveaux comptes. |

</details>

---

## 🗂️ Structure

<details>
<summary>Voir l'arborescence</summary>

```text
WinOptimize/
├── Start.ps1            paramètres, relance admin, exécutions
├── WinOptimize.cmd      lanceur (double-clic)
├── install.ps1          installation et mise à jour depuis GitHub
├── Update.cmd           mise à jour en un clic
├── core/
│   ├── Menu.ps1         écrans du menu interactif
│   ├── Style.ps1        couleurs 24 bits, dégradés, cadres
│   ├── Engine.ps1       moteur : simulation, sauvegarde, annulation
│   ├── Detect.ps1       détection du matériel, garde-fous FACEIT
│   ├── Custom.ps1       réglages scriptés et rapports
│   └── Common.ps1       journal, registre, listes protégées
├── catalog/             un fichier JSON par module, un objet par réglage
├── profiles/            Prudent et Complet
├── apps/winget.json     applications proposées
└── backups/             journaux, états, annulations (propres à chaque PC, hors du dépôt)
```

</details>

> [!WARNING]
> Les fichiers `.ps1` doivent rester en **UTF-8 avec BOM**, sinon les accents cassent sous PowerShell 5.1. Le `.gitattributes` fait garder à git chaque fichier octet pour octet.

---

<div align="center">

Licence [MIT](LICENSE)

</div>
