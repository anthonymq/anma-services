# ANMA Services — Site vitrine (`anma-services.com`)

Site statique d’**ANMA Services** (et pages web de l’application iPad et Android **Graine de Lecteur**), volontairement sans script, sans police distante, sans traceur ni formulaire.

## Structure

- `public/` : racine web exacte déployée sur GitHub Pages (review) et sur OVH (production).
- `scripts/check-site.py` : contrôle statique exécuté en CI (0 `<script>`, 0 `<form>`, 0 ressource externe, liens/ancres valides, `noindex` sur les mentions légales).
- `scripts/deploy-ovh.sh` : déploiement manuel local en SFTP chiffré (port 22) si besoin.
- `.github/workflows/preview-pages.yml` : validation + prévisualisation sur **GitHub Pages** (avec `robots.txt` bloquant l’indexation pour éviter tout doublon SEO avec `anma-services.com`).
- `.github/workflows/deploy-prod.yml` : déploiement manuel contrôlé vers la production OVH en SFTP + vérification HTTPS post-déploiement des 10 URLs.

## Prévisualisation locale

```sh
python3 -m http.server 8080 --bind 127.0.0.1 --directory public
```

Contrôle statique local :

```sh
python3 scripts/check-site.py
```

## Workflow Review → Production

1. **Review sur GitHub Pages**
   - Chaque `push` sur `main` (ou déclenchement manuel depuis n’importe quelle branche via **Actions → Review (GitHub Pages) → Run workflow**) valide le site et publie une prévisualisation.
2. **Déploiement en production (`anma-services.com`)**
   - Une fois la preview validée, lancer **Actions → Déploiement Production (OVH SFTP) → Run workflow** (option `dry_run` disponible).
   - Le workflow vérifie le site, transfère `public/` vers `www/` sur OVH en SFTP chiffré (sans jamais supprimer `.htaccess`), puis contrôle les 10 URLs HTTPS en `200 OK`.

## Configuration des secrets GitHub (environnement `production`)

Dans **Settings → Environments → `production`** :

| Type | Nom | Valeur |
|---|---|---|
| Secret (requis) | `OVH_SFTP_PASS` | Mot de passe SFTP OVH *(ou utiliser `OVH_SFTP_SSH_KEY` si clé SSH configurée sur OVH)* |
| Variable (requise) | `OVH_SFTP_HOST` | Hôte SFTP OVH (`ftp.clusterXXX.hosting.ovh.net`) |
| Variable (requise) | `OVH_SFTP_USER` | Identifiant SFTP OVH |
| Variable (optionnelle) | `OVH_SFTP_PORT` | `22` *(défaut)* |
| Variable (optionnelle) | `OVH_REMOTE_DIR` | `www` *(défaut)* |
| Variable (optionnelle) | `OVH_SFTP_HOST_KEY` | Empreinte `ssh-keyscan` du serveur OVH pour épinglage strict |

> **Synchronisation Graine de Lecteur** : la page `public/graine-de-lecteur/confidentialite/index.html` reprend la politique embarquée dans le dépôt iOS (`anthonymq/lecture` → `LectureNaturelle/confidentialite.txt`), et `confidentialite/android/index.html` celle de l’application Android (`android/app/src/graine/res/raw/confidentialite.txt`). En cas de modification, actualiser les textes ensemble.
