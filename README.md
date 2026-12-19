# DiagTrame

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?style=flat-square&logo=powershell&logoColor=white)
![WPF](https://img.shields.io/badge/UI-WPF%20Desktop-0078D4?style=flat-square)
![Windows](https://img.shields.io/badge/Platform-Windows%2010%2F11%20%7C%20Server-0078D6?style=flat-square&logo=windows&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-2ea44f?style=flat-square)

**DiagTrame** (`v10.0`) est une suite modulaire d'audit de sécurité, de diagnostic système/réseau et d'aide à l'exploitation Windows développée en **PowerShell + WPF**.

Conçue pour les contextes **Domaine Active Directory** comme pour les **PME/TPE en Workgroup**, l'application privilégie une exécution en **moindre privilège** (démarrage en mode Standard avec élévation administrateur à la demande) et des moteurs d'audit **en lecture seule** avec génération de rapports HTML/TXT vérifiés par empreinte **SHA-256**.

---

## Fonctionnalités principales

- **Poste & Diagnostic (`View.OneClick.ps1`, `View.Diagnostic.ps1`)** :
  - Diagnostic parallèle multi-sondes (matériel, intégrité S.M.A.R.T., réseau, services, journaux Windows) + vue 3D de l'architecture matérielle (`DiagTrame.Topo3D.ps1`).
  - Maintenance guidée 7 étapes, snapshots Avant/Après et recherche par symptôme sur une base locale de **75 fiches techniques** (`Core/Data/pannes-db.json`) avec palette de commandes rapide (`Ctrl+K`).
- **Audit Sécurité, Conformité & Active Directory (`View.Audit.ps1`)** :
  - **Conformité CIS L1 / ANSSI / MITRE ATT&CK** (`DiagTrame.ComplianceEngine.ps1`) : **44 règles déclaratives** en lecture seule, scoring pondéré par domaine avec plafonnement en cas de faille critique et export de scripts de correction (`-WhatIf`) + rollback (jamais exécutés automatiquement).
  - **Chasse Sigma sur journaux `.evtx`** (`DiagTrame.EventHunt.ps1`) : **15 règles légères** couvrant PowerShell (`4104`), effacement de journaux (`1102`), force brute/création de comptes (`4625`, `4720`), etc.
  - **Audit Active Directory furtif & Tier 0** (`DiagTrame.AdAudit.ps1`) : inspection ADSI lecture seule, détection de chemins d'escalade ACL vers le Tier 0, mode simulation hors-domaine et import JSON de labo.
  - **Découverte LAN 3D & Multi-postes** (`DiagTrame.NetworkScan.ps1`, `DiagTrame.Audit.ps1`) : découverte ARP/LAN, réconciliation anti-doublons (MAC/IP), générateur de collecteur portable (`Collect-Node.ps1`) et import multi-JSON.
  - **Audit de configuration réseau hors-ligne** (`DiagTrame.NetConfig.ps1`) : **46 règles** sur 3 baselines (`pare_feu.json`, `switch_acces.json`, `switch_coeur.json`) pour **Cisco IOS, HP/Aruba, FortiGate et pfSense**.
- **Rapports & Suivi Client (`View.CarnetRapport.ps1`, `DiagTrame.Report.ps1`)** :
  - Consolidation **NIST CSF 2.0** (6 fonctions), scoring comparatif **Avant/Après** (`DiagTrame.Scoring.ps1`), export HTML/TXT horodaté avec empreinte **SHA-256** et profils destinataires (`Client / Direction`, `Technique Admin`, `Complet`).
- **Assistant IA local optionnel (`DiagTrame.AI.ps1`, `View.AI.ps1`)** :
  - Orchestration facultative d'un moteur LLM local (configuration dans `Core/Data/ai-engine.default.json`) avec repli déterministe complet hors-ligne et garde-fous anti-fuite de données sensibles.

---

## Architecture du dépôt

```text
diagtrame/
├── DiagTrame.bat                  # Lanceur Windows moindre privilège (UTF-8, sans console)
├── Build-Packs.ps1                # Assembleur de packs autonomes avec contrôle statique sécurité & SHA256SUMS
├── AGENTS.md                      # Règles d'ingénierie et de pilotage d'agent IA du monorepo
├── Core/                          # Socle partagé (journalisation, validation, scoring, rapports, clients)
│   ├── Trousse-Diag-GUI.ps1       # Point d'entrée principal WPF, orchestration asynchrone et thèmes Clair/Sombre
│   ├── DiagTrame.Logging.ps1      # Logs thread-safe avec rotation automatique (> 2 Mo)
│   ├── DiagTrame.Validation.ps1   # Validation stricte des entrées et garde-fou moindre privilège
│   ├── DiagTrame.Scoring.ps1      # Scoring pondéré, plafonnement critique et calcul Avant/Après
│   ├── DiagTrame.Report.ps1       # Générateur de rapports HTML/TXT NIST CSF 2.0 + SHA-256
│   ├── DiagTrame.Clients.ps1      # Gestion isolée des dossiers clients et snapshots
│   ├── UI/                        # Fenêtre XAML externe (DiagTrame.MainWindow.xaml), vues et contrôleurs WPF
│   ├── Data/                      # Catalogues JSON (75 pannes, 44 règles CIS/ANSSI, 15 règles Sigma, config IA)
│   └── Baselines/                 # Baselines CIS réseau JSON (pare-feu, switch d'accès, switch cœur)
├── Modules/                       # 11 modules métier autonomes (chargés à la demande, découplés de WPF)
│   ├── DiagTrame.ComplianceEngine.ps1
│   ├── DiagTrame.AdAudit.ps1
│   ├── DiagTrame.EventHunt.ps1
│   ├── DiagTrame.Audit.ps1
│   ├── DiagTrame.LocalSecurity.ps1
│   ├── DiagTrame.HardwareHealth.ps1
│   ├── DiagTrame.NetworkScan.ps1
│   ├── DiagTrame.NetConfig.ps1
│   ├── DiagTrame.Topo3D.ps1
│   ├── DiagTrame.KnowledgeBase.ps1
│   └── DiagTrame.AI.ps1
├── Tests/                         # Banc de validation automatisé et recette Windows Sandbox
│   ├── Test-DiagTrameSuite.ps1    # 44 contrôles (AST, PSScriptAnalyzer, XAML, smoke-tests, STA WPF)
│   ├── Sandbox-Test-Pack1.ps1     # Script de recette hors-ligne dans Windows Sandbox
│   └── Test-Pack1-Sandbox.wsb     # Descripteur Windows Sandbox (réseau coupé, dossiers en lecture seule)
└── docs/                          # Emplacement dédié aux captures d'écran et schémas
```

---

## Approche Vibe Coding & IA

Ce projet a été conçu et itéré dans une démarche de **Vibe Coding structuré** (pilotage d'agents IA orienté ingénierie système) :

1. **Cadre de gouvernance explicite (`AGENTS.md`)** : chaque session de développement s'appuie sur un contrat technique versionné imposant l'architecture Monorepo (`Core/` vs `Modules/`), l'encodage strict UTF-8 BOM, l'interdiction des fichiers `.backup.ps1` et la traçabilité Git.
2. **Découpage modulaire et découplage UI** : les moteurs métier dans `Modules/` sont isolés de WPF (`0` dépendance `PresentationFramework`) afin d'être chargés paresseusement (*lazy loading*) et testables unitairement en ligne de commande.
3. **Vérification systématique par les tests (`Tests/`)** : chaque évolution est validée par **`Test-DiagTrameSuite.ps1`** (**44 contrôles automatisés** : parsing AST `Parser::ParseFile`, analyse statique `PSScriptAnalyzer`, validation XAML, jeux simulés AD Tier 0 / Sigma / LAN / NetConfig, tests WPF en runspace STA sur les thèmes Clair/Sombre et résolutions `1024 px` / `1920 px`).
4. **Recette en environnement isolé** : les livrables générés par `Build-Packs.ps1` passent une barrière statique anti-écriture/anti-obfuscation (`0 Invoke-Expression`, `0 Base64`, `0 écriture registre/service`) puis sont validés hors-ligne dans **Windows Sandbox** (`Tests/Test-Pack1-Sandbox.wsb`) et en labo virtuel.

---

## Prérequis & Lancement rapide

### Prérequis
- **Windows 10 / 11** ou **Windows Server** avec **Windows PowerShell 5.1** (natif).
- Optionnel pour les tests statiques : module [`PSScriptAnalyzer`](https://www.powershellgallery.com/packages/PSScriptAnalyzer) (`Install-Module PSScriptAnalyzer -Scope CurrentUser`).
- Optionnel pour les fonctionnalités IA embarquées : serveur local compatible API OpenAI (ex. `llama-server` dans un dossier local `_IA/`, non inclus dans ce dépôt).

### Lancement de l'interface graphique
Double-cliquez sur **`DiagTrame.bat`** à la racine du dépôt, ou lancez depuis PowerShell :

```powershell
.\DiagTrame.bat
```

### Exécution de la suite de tests automatisés
```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Tests\Test-DiagTrameSuite.ps1
```

### Assemblage de packs locaux (`Build-Packs.ps1`)
`Build-Packs.ps1` permet d'extraire des composants lecture seule depuis `Core/` et `Modules/` pour générer une archive ZIP et son manifeste `SHA256SUMS.txt` dans `Dist/` (les dossiers `Packs/` et `Dist/` sont volontairement exclus de ce dépôt vitrine via `.gitignore`).

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Build-Packs.ps1 -Pack Pack1-Audit-Securite
```

---

## Captures d'écran

## Captures d'écran

### 1. Cockpit Poste & Diagnostic
Vue synthétique de l'état matériel/système, maintenance guidée en 7 étapes, état des périphériques et lancement d'audit PME.
![Cockpit Poste & Diagnostic](docs/diagtrame%20(5).png)

### 2. Topologie matérielle 3D (Inspecteur Composants)
Représentation 3D interactive de la machine (Carte Mère/OS, CPU, RAM, Stockage SMART, Réseau et Services critiques).
![Architecture PC 3D](docs/diagtrame%20(3).png)

### 3. Audit Sécurité, Conformité CIS / ANSSI & Active Directory
Moteur déclaratif lecture seule (CIS L1, ANSSI, MITRE ATT&CK), chasse Sigma, parc LAN 3D, Active Directory et remédiation GPO.
![Audit Conformité CIS / ANSSI](docs/diagtrame%20(6).png)

### 4. Système & Pilotes — Chaîne des services critiques
Graphe de dépendances en temps réel (`RpcSs` → `Dhcp`, `Dnscache`, `wuauserv`, `bits`, `Spooler`, `Winmgmt`) avec relance ciblée.
![Chaîne des services critiques](docs/diagtrame%20(1).png)

### 5. Moteur IA local & Sondes Matériel / Cybersécurité
Pilotage du moteur LLM local (`llama-server.exe`) et sondes rapides (S.M.A.R.T., clé OEM, pare-feu, BitLocker, SMBv1, admins locaux).
![Moteur IA local et sondes cybersécurité](docs/diagtrame%20(4).png)

### 6. Rapport d'intervention (NIST CSF 2.0 & SHA-256)
Consolidation multi-modules, choix du profil destinataire (Client / Technique / Complet), synthèse IA et chasse Sigma `.evtx`.
![Rapport d'intervention](docs/diagtrame%20(2).png)

---

## Avertissement

**DiagTrame** est un outil conçu exclusivement pour l'administration système et réseau légitime, l'audit interne autorisé et les environnements de laboratoire/formation (TSSR, labos virtuels Active Directory / Workgroup). N'exécutez jamais d'audit réseau ou système sans l'autorisation explicite du propriétaire de l'infrastructure.
