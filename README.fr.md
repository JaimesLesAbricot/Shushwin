<div align="center">

# ⚡ Shushwin

**Optimisation de Windows 11 par profils : simulée, sauvegardée, annulable.**
Pour un PC de jeu (FACEIT, Vanguard : rien de ce que l'anti-triche exige n'est touché) ou de bureautique.

🇬🇧 [English](README.md) · 🇫🇷 Français

![Windows 11](https://img.shields.io/badge/Windows-11-0078D4?style=for-the-badge&logo=windows11&logoColor=white)
![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-5391FE?style=for-the-badge&logo=powershell&logoColor=white)
![Exigences anti-triche gardées](https://img.shields.io/badge/anti--triche-exigences%20gard%C3%A9es-FF5500?style=for-the-badge)
![Version 1.2.2](https://img.shields.io/badge/version-1.2.2-C792EA?style=for-the-badge)
![Licence MIT](https://img.shields.io/badge/licence-MIT-2EA44F?style=for-the-badge)

[Installer](#installation) · [Le menu](#menu) · [Ce qui est optimisé](#reglages) · [Sécurité](#securite) · [Tests](#tests) · [Ligne de commande](#cli)

</div>

---

## ✨ En bref

|  |  |
|---|---|
| 🔍 **Analyse d'abord** | Chaque écran lit l'état réel du PC et n'applique que ce qui reste à faire. |
| 🧪 **Simulation** | Voir chaque changement avant de l'appliquer, sans rien modifier. |
| 💾 **Sauvegarde et annulation** | État d'origine enregistré, export `.reg`, point de restauration, `Rollback.ps1` par application. |
| 🎮 **Jeu ou bureautique** | L'usage choisi au premier lancement règle les profils : les réglages de jeu ne s'appliquent qu'en mode Jeu. |
| 🛡️ **Garde-fous** | TPM 2.0, Secure Boot, VBS, HVCI et IOMMU sont protégés dans les deux usages, même si un fichier du catalogue est modifié. |
| 🌐 **Français ou anglais** | Suit la langue de Windows ; touche `L` ou `-Lang` pour changer. |
| ✅ **Vérification à la demande** | Repère les réglages que Windows a défaits après une mise à jour. Aucune tâche planifiée. |
| 🔄 **Mise à jour en un clic** | `Update.cmd` récupère la dernière version en gardant les sauvegardes. |
| 🧹 **Purge des journaux** | Supprime les vieilles simulations et vieux rapports, jamais ce qui sert à annuler. |
| 🧪 **Tests automatiques** | `Test.ps1` vérifie fichiers, catalogue, profils, garde-fous et confidentialité, sans rien installer. |

---

## 📸 Aperçu

<p align="center">
  <img src=".github/screenshots/fr/accueil.png" alt="Accueil du menu : machine, garde-fous anti-triche, profils et outils" width="720">
</p>

<details>
<summary>Plus de captures : bilan d'un profil, vérification, rapport</summary>

**Bilan du profil Complet** : ce qui est en place, ce qui reste, le risque de chaque réglage.

<img src=".github/screenshots/fr/bilan.png" alt="Bilan du profil Complet" width="720">

**Vérification (touche V)** : ce que Windows a défait, ce qui se lit en admin, les nettoyages possibles.

<img src=".github/screenshots/fr/verification.png" alt="Écran de vérification" width="720">

**Fin du rapport (touche 4)** : conseils de jeu et points à surveiller.

<img src=".github/screenshots/fr/rapport-bilan.png" alt="Fin du rapport" width="720">

</details>

---

<a id="installation"></a>

## 📦 Installation

Dans une console **PowerShell** (pas besoin d'admin) :

```powershell
irm https://github.com/JaimesLesAbricot/Shushwin/releases/latest/download/get.ps1 | iex
```

Elle télécharge la dernière version dans `%LOCALAPPDATA%\Shushwin`, crée le raccourci **Shushwin** sur le Bureau (avec son icône) et ouvre le menu.

> [!TIP]
> Tu préfères lire avant de lancer ? Télécharge `install.ps1` depuis la [dernière Release](https://github.com/JaimesLesAbricot/Shushwin/releases/latest), lis-le, puis lance `powershell -ExecutionPolicy Bypass -File .\install.ps1`.

### 🎒 Version portable

Télécharge **`Shushwin.zip`** depuis la page [Releases](https://github.com/JaimesLesAbricot/Shushwin/releases/latest), extrais-le où tu veux (clé USB comprise) et double-clique sur **`Shushwin.cmd`**. Rien n'est installé ; les sauvegardes se rangent dans le dossier `backups\` à côté.

### 🔄 Mettre à jour

Double-clic sur **`Update.cmd`** dans `%LOCALAPPDATA%\Shushwin` (ou relancer la commande d'installation) : récupère la dernière Release. Le dossier `backups\` est conservé, tes annulations restent possibles.

> [!TIP]
> Sur une copie de développement (dossier cloné avec git), l'installateur refuse de l'écraser : utilise `git pull`.

---

## 🚀 Lancer

Double-clic sur le raccourci du Bureau ou sur **`Shushwin.cmd`** : il passe outre la stratégie d'exécution de Windows pour ce lancement seulement.

Le menu tourne **sans droits administrateur** : analyse, bilan, simulation et rapport s'y font.
Pour appliquer ou annuler, Windows demande l'accord administrateur et l'opération s'ouvre dans une fenêtre à part. Sous PowerShell 7, le script se relance tout seul sous 5.1.

---

<a id="menu"></a>

## 🎛️ Le menu

Au premier lancement, le menu demande l'usage du PC : **Jeu** ou **Bureautique**. L'accueil résume le PC et les droits, les garde-fous (« Anti-triche » en Jeu, « Sécurité » en Bureautique), la dernière application et la dernière vérification (avec les nettoyages possibles). Dans chaque écran, `R` ou Échap revient en arrière.

| Touche | Action | Détail |
|:---:|---|---|
| `1` | **Profil Prudent** | Réglages verts uniquement, sans effet de bord connu. |
| `2` | **Profil Complet** | Verts et orange validés. |
| `U` | **Usage** | Jeu ou Bureautique : change les profils `1` et `2` et la vérification. |
| `3` | **Choix libre** | Tous les réglages par module. On coche `1,3` ou `2-5`, `T` pour tout ce qui reste. |
| `V` | **Vérifier** | En place, **défaits** par Windows, pas encore appliqués, à lire en admin. Les nettoyages sont proposés à part avec la place à gagner (`N`). `D` réapplique les défaits ; après une application, la vérification est refaite. |
| `4` | **Rapport** | Garde-fous, sécurité, pilotes, BIOS, stabilité sur 30 jours, SSD et gros dossiers, démarrage, réseau, conseils CS2. `H` l'ouvre en HTML. |
| `5` | **Applications** | Installation de logiciels avec winget. |
| `6` | **Annuler** | Revenir sur une application précédente, avec date et réglages concernés. |
| `7` | **Sauvegardes** | Inventaire par type, purge des vieux journaux, ouverture du dossier. |
| `W` | **Widgets (gpedit)** | Démarche pas à pas pour la seule étape manuelle (affiché tant qu'elle n'est pas faite). |
| `A` | **Passer en admin** | Rouvre le menu en administrateur : tout se lit, plus d'accord à chaque application. |
| `L` | **English** | Passe le menu en anglais (et inversement) ; le choix est gardé. |

Les quatre profils :

| | Prudent (vert) | Complet (vert + orange) |
|---|:---:|:---:|
| 🎮 **Jeu** : Haute performance, Mode Jeu, souris, USB, CS2, contrôle FACEIT et Vanguard | 81 | 134 |
| 💼 **Bureautique** : vie privée, IA, interface, nettoyage, sécurité, aucun réglage de jeu | 75 | 122 |

Dans un profil, le bilan montre ce qui est en place et ce qui reste : `A` applique, `S` simule. Une touche suffit partout, `Échap` revient en arrière.

---

<a id="reglages"></a>

## 🧩 Ce qui est optimisé

137 réglages répartis en 13 modules. 🟢 **vert** : sans risque connu · 🟠 **orange** : contrepartie à connaître, expliquée dans le bilan.

| Module | Contenu | 🟢 | 🟠 |
|---|---|:---:|:---:|
| `PRIV` | Vie privée et télémétrie (presse-papiers, recherche, écran de verrouillage, accès des applis…) | 21 | 4 |
| `IA` | IA, pubs et suggestions (Copilot, Recall, Widgets, Bloc-notes…) | 12 | 1 |
| `APP` | Applis préinstallées, Xbox, Edge et OneDrive (Gaming Services et Minecraft gardés) | 4 | 3 |
| `SVC` | Services et tâches planifiées | 10 | 1 |
| `WU` | Windows Update (heures d'activité, prévenir avant redémarrage…) | 6 | 2 |
| `PERF` | Performance et jeu | 16 | 2 |
| `UI` | Interface et Explorateur (menu clic droit complet, raccourcis d'accessibilité…) | 17 | – |
| `NET` | Réseau (économie d'énergie, DNS chiffré, WPAD) | 4 | 1 |
| `CLEAN` | Nettoyage disque (vidages mémoire, journaux, anciens pilotes, stockage réservé ; Windows.old toujours gardé) | 7 | 3 |
| `DRV` | Pilotes et BIOS (rapports) | 4 | – |
| `TIER` | Logiciels tiers et rapport démarrage | 4 | – |
| `TEL` | Télémétrie de Firefox, Office et VS Code | 3 | – |
| `SEC` | Sécurité (SMBv1, LLMNR, NetBIOS, AutoRun, Bureau à distance, macros Office…) | 10 | 2 |

> [!IMPORTANT]
> **Jamais touché** : VBS, HVCI, hyperviseur, Secure Boot, TPM, DEP, service FACEIT, Windows Update, BITS, Microsoft Store et Defender (aucune exclusion).

---

<a id="securite"></a>

## 🛡️ Sécurité

- 📝 Avant chaque modification, l'état réel est enregistré dans `backups\<date>-application\state.json`.
- ↩️ `Rollback.ps1` dans ce dossier remet tout dans l'état d'origine (les applis supprimées sont réenregistrées si possible, sinon le lien du Store est donné).
- 🧷 Point de restauration système et export `.reg` des clés touchées avant chaque application.
- 🧹 La purge (touche `7` ou `-Purge`) ne supprime que les journaux de simulation, de rapport et de vérification, en gardant les 3 plus récents de chaque type. Les dossiers d'application ne sont **jamais** supprimés.
- 🚫 Les garde-fous de `core\Common.ps1` refusent de toucher aux services, paquets et clés protégés, même si un JSON du catalogue est modifié.

---

<a id="tests"></a>

## 🧪 Tests

```powershell
powershell -ExecutionPolicy Bypass -File .\Test.ps1         # tests rapides, sur des éléments jetables supprimés ensuite (en admin : tout est testé)
powershell -ExecutionPolicy Bypass -File .\Test.ps1 -Full   # + simulation complète du profil Complet
```

| Groupe | Ce qui est vérifié |
|---|---|
| Fichiers | BOM des `.ps1`, syntaxe PowerShell, CRLF des `.cmd`, JSON valides |
| Catalogue | Identifiants uniques et bien préfixés, risques, actions, scripts existants, conditions connues |
| Profils | Quatre profils (usage × niveau), Prudent inclus dans Complet et **100 % vert**, Bureautique sans réglage de jeu |
| Langues | Chaque texte traduit dans `lang\en.json`, mêmes `{0}`, aucune traduction orpheline ni reste de français |
| Garde-fous | Aucune action ne vise un élément protégé ; VBS, Secure Boot, FACEIT, Defender bien refusés |
| Vérification | Nettoyages et rapports hors de la référence, CLEAN-10 vérifié, réglage illisible sans admin ni « à faire » ni défait |
| Purge | Plan correct, dossiers d'application jamais touchés, rien hors de `backups\` |
| Appliquer puis annuler | Moteur réel sur une clé jetable de `HKCU` : application, deuxième passage, annulation identique à l'origine |
| Services et tâches | Tâche jetable désactivée puis réactivée ; faux service (en admin) changé puis remis, absents vus « en place » |
| Nettoyage et HTML | Nettoyage par âge dans un dossier jetable ; rapport HTML complet et échappé |
| Confidentialité | Aucune adresse e-mail personnelle dans les fichiers ni dans l'historique git |

Le code de sortie vaut le nombre de tests en échec : à lancer avant chaque commit.

---

<a id="cli"></a>

## 💻 Ligne de commande

```powershell
.\Start.ps1 -Profil Complet -DryRun            # simulation, rien n'est modifié
.\Start.ps1 -Usage Bureau -Profil Prudent      # profil bureautique (Jeu par défaut ou selon le menu)
.\Start.ps1 -Lang en                           # menu en anglais
.\Start.ps1 -Profil Complet -Module PRIV       # applique un seul module
.\Start.ps1 -Id PERF-11 -DryRun                # réglage hors profil (MPO)
.\Start.ps1 -Report                            # garde-fous FACEIT, pilotes, BIOS, stabilité, SSD, réseau
.\Start.ps1 -Apps -AppCategory Jeu             # applis winget d'une catégorie
.\Start.ps1 -Rollback .\backups\<dossier>      # annule une exécution
.\Start.ps1 -Check                             # vérification en console (comme V dans le menu)
.\Start.ps1 -Purge -DryRun                     # vieux journaux qui seraient supprimés
.\Start.ps1 -Purge -Keep 5                     # purge en gardant les 5 plus récents par type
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
Shushwin/
├── Start.ps1            paramètres, relance admin, exécutions
├── Shushwin.cmd      lanceur (double-clic)
├── get.ps1              amorce de l'installation en une commande (irm | iex)
├── install.ps1          installation et mise à jour depuis la dernière Release
├── VERSION              numéro de version (Release vX.Y.Z)
├── Update.cmd           mise à jour en un clic
├── Test.ps1             tests automatiques (sans dépendance)
├── core/
│   ├── Menu.ps1         accueil du menu interactif
│   ├── Screens.ps1      autres écrans (bilan, vérification, choix, annulation)
│   ├── Layout.ps1       mise en page, saisie, rendu du rapport
│   ├── Style.ps1        couleurs 24 bits, dégradés, cadres
│   ├── Engine.ps1       moteur : simulation, sauvegarde, annulation
│   ├── Detect.ps1       détection du matériel, garde-fous FACEIT
│   ├── Custom.ps1       réglages scriptés
│   ├── Reports.ps1      rapports en lecture seule
│   ├── Maintenance.ps1  vérification (V) et purge des sauvegardes
│   └── Common.ps1       journal, registre, listes protégées
├── catalog/             un fichier JSON par module, un objet par réglage
├── profiles/            gaming-safe, gaming-full, office-safe, office-full
├── lang/en.json         traductions anglaises (le français sert de clé)
├── apps/winget.json     applications proposées
├── assets/shushwin.ico  icône du raccourci
├── tools/               New-Icon.ps1 (icône), New-Release.ps1 (publication) ; hors du zip
└── backups/             journaux, états, annulations (propres à chaque PC, hors du dépôt)
```

</details>

> [!WARNING]
> Les fichiers `.ps1` doivent rester en **UTF-8 avec BOM**, sinon les accents cassent sous PowerShell 5.1. Le `.gitattributes` fait garder à git chaque fichier octet pour octet.

---

## ⚠️ Avertissement

Shushwin modifie des réglages du système. Chaque application crée un point de restauration et un `Rollback.ps1`, et tout peut être simulé avant, mais **tu l'utilises à tes risques** : il est fourni tel quel, sans garantie (voir la [licence](LICENSE)). Il a surtout été testé sur un PC (AMD Ryzen, Radeon) ; Intel et NVIDIA sont couverts par des tests simulés. Les retours sur d'autres machines sont bienvenus dans les [issues](https://github.com/JaimesLesAbricot/Shushwin/issues).

Shushwin est un projet indépendant, **ni affilié ni approuvé** par FACEIT, Riot Games (Vanguard), Valve, Microsoft, AMD, NVIDIA ou Intel. Leurs noms ne servent qu'à décrire la compatibilité.

Pour signaler un problème de sécurité, voir [SECURITY.md](SECURITY.md).

## 🤝 Contributions

C'est un projet personnel : **les pull requests ne sont pas acceptées** et seront fermées sans relecture. Les signalements de bugs et les retours matériel sont bienvenus dans les [issues](https://github.com/JaimesLesAbricot/Shushwin/issues/new/choose). Grâce à la licence MIT, tu es libre de le copier (fork) et de l'adapter pour toi.

## 🙏 Crédits

Quelques réglages (`PERF-14` à `PERF-18`, `UI-11`, `UI-12`, `SEC-01`) viennent des réglages verts d'[AtlasOS](https://github.com/Atlas-OS/Atlas), repris un par un.

---

<div align="center">

Licence [MIT](LICENSE)

</div>
