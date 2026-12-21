# Security / Sécurité

🇬🇧 English · 🇫🇷 [Français](#français)

## Reporting a vulnerability

Shushwin runs as administrator and changes system settings, so security issues matter. Examples: a setting that weakens Windows security without saying so, a way to make the installer download or run something else, a guard rail (VBS, HVCI, Secure Boot, TPM, Defender…) that can be bypassed.

**Do not open a public issue for this.** Use **Security → Report a vulnerability** on this repository (private report, only visible to the maintainer). Please include the Shushwin version (`VERSION` file or menu title), the Windows version, and the steps or the log (`backups\<date>-<type>\journal.log`).

You will get an answer as soon as possible. A fix is published as a new Release, and the report is credited unless you prefer otherwise.

## Supported versions

Only the latest Release is supported. Update with `Update.cmd` or the install command.

## Not a vulnerability

- An anti-cheat refusing to start: that is a bug, open a normal issue (with the report from menu key `4`).
- A setting Windows reverts after an update: menu key `V` shows and reapplies it.

---

## Français

### Signaler une faille

Shushwin tourne en administrateur et modifie des réglages du système : les problèmes de sécurité comptent. Exemples : un réglage qui affaiblit la sécurité de Windows sans le dire, un moyen de faire télécharger ou lancer autre chose par l'installateur, un garde-fou (VBS, HVCI, Secure Boot, TPM, Defender…) qu'on peut contourner.

**N'ouvre pas d'issue publique pour ça.** Utilise **Security → Report a vulnerability** sur ce dépôt (signalement privé, visible seulement du mainteneur). Indique la version de Shushwin (fichier `VERSION` ou titre du menu), la version de Windows, et les étapes ou le journal (`backups\<date>-<type>\journal.log`).

Tu auras une réponse dès que possible. La correction sort dans une nouvelle Release, et le signalement est crédité, sauf si tu préfères le contraire.

### Versions suivies

Seule la dernière Release est suivie. Mise à jour avec `Update.cmd` ou la commande d'installation.

### Ce qui n'est pas une faille

- Un anti-triche qui refuse de se lancer : c'est un bug, ouvre une issue normale (avec le rapport de la touche `4` du menu).
- Un réglage que Windows remet après une mise à jour : la touche `V` du menu le montre et le réapplique.
