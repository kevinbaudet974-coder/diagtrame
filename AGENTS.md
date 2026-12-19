# Regles projet DiagTrame - Monorepo Commercial v1 (C:\DiagTrame)

- Langue : repondre systematiquement en francais, de facon claire, directe et structuree.
- Cible : Entreprises Domaine Active Directory ET PME/TPE sans AD (Workgroup).
- Architecture Monorepo :
  - Core\ : socle partage (DiagTrame.Logging.ps1, DiagTrame.Report.ps1, DiagTrame.Scoring.ps1, DiagTrame.Validation.ps1, DiagTrame.Clients.ps1, UI\, Data\, Baselines\, Trousse-Diag-GUI.ps1).
  - Modules\ : modules metier (ComplianceEngine, EventHunt, LocalSecurity, Audit, AdAudit, AI, HardwareHealth, KnowledgeBase, NetConfig, NetworkScan, Topo3D).
  - Packs\ : packs commerciaux autonomes (ex. Pack1-Audit-Securite).
  - Build-Packs.ps1 : assemble les packs ZIP et genere SHA256SUMS.txt.
- Dossiers : _Build\ (Build-DiagTrame-Exe.ps1, Signer-Outil-Labo.ps1), DiagTrame.bat a la racine, Exports\, Clients\, Tests\ (Test-DiagTrameSuite.ps1).
- Ne jamais creer de fichier *.backup.ps1 : le projet est versionne sous Git (branche active commercial-v1).
- Encodage obligatoire : UTF-8 avec BOM unique sur tous les fichiers modifies (.ps1, .md, etc.).
- Tracabilite Git obligatoire : verifier git status -s, executer git add puis git commit -m "<type>: <resume court>" et afficher le hash du commit.
