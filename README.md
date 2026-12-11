# Termux sur émulateur Android (GitHub Actions)

Ce dépôt démarre un émulateur Android x86_64 (API 30) sur un runner GitHub Actions Linux
avec KVM, puis y installe la dernière version officielle de Termux.

## Lancer

1. Onglet **Actions** → **Termux on Android emulator** → **Run workflow**.
2. Une fois le job terminé, télécharge l'artefact `termux-result` (capture d'écran + journal).

Le résultat contient la version d'Android, l'ABI, la source de l'APK et un statut `OK` ou `FAIL`.

## Notes

- L'APK n'est pas versionné : il est téléchargé à chaque exécution depuis les releases de `termux/termux-app`.
- Aucun secret n'est stocké dans ce dépôt.
