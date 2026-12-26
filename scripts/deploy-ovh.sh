#!/usr/bin/env bash
set -euo pipefail

HOST="${OVH_HOST:-}"
PORT="${OVH_PORT:-22}"
USER="${OVH_USER:-}"
REMOTE_DIR="${OVH_REMOTE_DIR:-www}"
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    -h|--help)
      cat <<EOF
Usage: OVH_HOST=ftp.clusterXXX.hosting.ovh.net OVH_USER=votre_login $0 [--dry-run]

Déploie public/ sur OVH en SFTP chiffré (port 22) depuis un poste local.
Variables :
  OVH_HOST (requis hors --dry-run)
  OVH_USER (requis hors --dry-run)
  OVH_PORT=$PORT
  OVH_REMOTE_DIR=$REMOTE_DIR
EOF
      exit 0
      ;;
    *)
      echo "Option inconnue : $arg" >&2
      exit 1
      ;;
  esac
done

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PUBLIC_DIR="$REPO_ROOT/public"

python3 "$REPO_ROOT/scripts/check-site.py"

STAGE_DIR="$(mktemp -d /tmp/anma-ovh-stage.XXXXXX)"

cleanup() {
  unset OVH_PASS || true
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

cp -R "$PUBLIC_DIR/." "$STAGE_DIR/"
find "$STAGE_DIR" -name '.DS_Store' -delete

echo "=== Fichiers prêts pour l'envoi SFTP (port ${PORT}) vers ${USER}@${HOST}:${REMOTE_DIR}/ ==="
(cd "$STAGE_DIR" && find . -type f | sort | sed 's|^\./|  |')
echo ""

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "[dry-run] Aucune connexion SFTP effectuée."
  exit 0
fi

if [[ -z "$HOST" || -z "$USER" ]]; then
  echo "Erreur : définissez OVH_HOST et OVH_USER (ex. OVH_HOST=... OVH_USER=... $0)." >&2
  exit 1
fi

read -rs -p "Mot de passe SFTP (${USER}@${HOST}) : " OVH_PASS </dev/tty
echo ""
export OVH_PASS

sftp_run() {
  local cmds_file="$STAGE_DIR/sftp-cmds.txt"
  cat > "$cmds_file"
  HOST="$HOST" PORT="$PORT" USER="$USER" CMDS_FILE="$cmds_file" expect <<'EXPECT_EOF'
    set timeout 180
    log_user 1
    set fp [open $env(CMDS_FILE) r]
    set lines [split [read $fp] "\n"]
    close $fp

    spawn sftp -P $env(PORT) \
      -o StrictHostKeyChecking=accept-new \
      -o PubkeyAuthentication=no \
      -o PreferredAuthentications=password,keyboard-interactive \
      "$env(USER)@$env(HOST)"

    set authed 0
    expect {
      -re "(?i)password:" {
        if {$authed > 0} {
          puts stderr "\nErreur : mot de passe refusé par OVH."
          exit 2
        }
        incr authed
        send -- "$env(OVH_PASS)\r"
        exp_continue
      }
      "Permission denied" {
        puts stderr "\nErreur : authentification SFTP refusée."
        exit 2
      }
      "sftp>" {}
      eof {
        puts stderr "\nErreur : connexion SFTP fermée avant l'invite."
        exit 3
      }
      timeout {
        puts stderr "\nErreur : délai d'attente SFTP dépassé."
        exit 4
      }
    }

    foreach cmd $lines {
      set trimmed [string trim $cmd]
      if {$trimmed eq ""} continue
      send -- "$trimmed\r"
      expect {
        "sftp>" {}
        eof {
          puts stderr "\nErreur : connexion interrompue pendant : $trimmed"
          exit 5
        }
        timeout {
          puts stderr "\nErreur : timeout pendant : $trimmed"
          exit 6
        }
      }
    }

    send -- "bye\r"
    expect eof
EXPECT_EOF
}

echo ""
echo "=== Contenu actuel de ${REMOTE_DIR}/ ==="
sftp_run <<EOF
ls -la ${REMOTE_DIR}
EOF

echo ""
read -r -p "Confirmer le déploiement vers '${REMOTE_DIR}/' (sans supprimer .htaccess) ? [o/N] " CONFIRM </dev/tty
if [[ ! "$CONFIRM" =~ ^[oOyY]$ ]]; then
  echo "Déploiement annulé."
  exit 0
fi

# Construire les commandes SFTP dynamiquement à partir de public/
{
  echo "cd ${REMOTE_DIR}"
  (cd "$STAGE_DIR" && find . -type d ! -path . | sort | sed 's|^\./|mkdir |')
  (cd "$STAGE_DIR" && find . -type f | sort | while read -r rel; do
    clean="${rel#./}"
    echo "put \"$STAGE_DIR/$clean\" \"$clean\""
  done)
} | sftp_run

echo ""
echo "=== Vérification HTTPS sur https://anma-services.com ==="
URLS=(
  "https://anma-services.com/"
  "https://anma-services.com/mentions-legales/"
  "https://anma-services.com/graine-de-lecteur/"
  "https://anma-services.com/graine-de-lecteur/support/"
  "https://anma-services.com/graine-de-lecteur/confidentialite/"
  "https://anma-services.com/graine-de-lecteur/confidentialite/android/"
  "https://anma-services.com/assets/anma.css"
  "https://anma-services.com/assets/signe.svg"
  "https://anma-services.com/assets/anma.webp"
  "https://anma-services.com/assets/architecte-si.jpg"
)
FAIL=0
for url in "${URLS[@]}"; do
  code="$(curl -sS -o /dev/null -w '%{http_code}' "$url")"
  printf "  [%s] %s\n" "$code" "$url"
  if [[ "$code" != "200" ]]; then
    FAIL=1
  fi
done

if [[ "$FAIL" -ne 0 ]]; then
  echo "Attention : au moins une URL n'a pas renvoyé 200." >&2
  exit 1
fi
echo "Déploiement SFTP terminé et vérifié (10/10 URLs en 200 OK)."
