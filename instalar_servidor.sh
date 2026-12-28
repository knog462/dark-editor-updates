#!/usr/bin/env bash
# Dark Editor — instalador do servidor (Ubuntu 22.04/24.04).
# Uso (como root):  curl -fsSL https://raw.githubusercontent.com/knog462/dark-editor-updates/main/instalar_servidor.sh | bash
# Rodar de novo atualiza o app e mantém seus dados (config, presets).
set -euo pipefail

DIR=/opt/darkeditor
REPO=https://raw.githubusercontent.com/knog462/dark-editor-updates/main
SERVICE=darkeditor-bot

[ "$(id -u)" = 0 ] || { echo "Rode como root."; exit 1; }

echo "==> Instalando programas (ffmpeg, python)…"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq ffmpeg python3 python3-venv python3-pip curl unzip >/dev/null

echo "==> Baixando a versão mais nova do Dark Editor…"
TMP=$(mktemp -d)
curl -fsSL "$REPO/latest.json?t=$(date +%s)" -o "$TMP/latest.json"
ZIP=$(python3 -c "import json;print(json.load(open('$TMP/latest.json'))['zip'])")
SHA=$(python3 -c "import json;print(json.load(open('$TMP/latest.json')).get('sha256',''))")
case "$ZIP" in http*) URL="$ZIP";; *) URL="$REPO/$ZIP";; esac
curl -fSL "$URL" -o "$TMP/app.zip"
if [ -n "$SHA" ]; then
  echo "$SHA  $TMP/app.zip" | sha256sum -c --quiet - || { echo "Arquivo corrompido."; exit 1; }
fi
mkdir -p "$TMP/x" "$DIR"
unzip -q "$TMP/app.zip" -d "$TMP/x"
SRC="$TMP/x"
# o zip pode ter uma pasta por fora
if [ ! -d "$SRC/unicalizer" ]; then SRC=$(dirname "$(find "$TMP/x" -maxdepth 3 -type d -name unicalizer | head -1)"); fi
# copia sem apagar os dados do servidor
for item in "$SRC"/* "$SRC"/.[!.]*; do
  [ -e "$item" ] || continue
  name=$(basename "$item")
  case "$name" in
    presets_aprendidos.json|memoria_edicoes.json|pesos_edicoes.json|last_session.json) continue;;
  esac
  if [ "$name" = servidor ]; then
    mkdir -p "$DIR/servidor"
    for f in "$item"/*; do
      case "$(basename "$f")" in config.json|trabalho|sessao_bot*) continue;; esac
      cp -r "$f" "$DIR/servidor/"
    done
  else
    rm -rf "$DIR/$name"; cp -r "$item" "$DIR/"
  fi
done
rm -rf "$TMP"
mkdir -p "$DIR/servidor/trabalho"

echo "==> Preparando o Python…"
[ -d "$DIR/venv" ] || python3 -m venv "$DIR/venv"
"$DIR/venv/bin/pip" install -q --upgrade pip
"$DIR/venv/bin/pip" install -q -r "$DIR/servidor/requirements.txt"

CFG="$DIR/servidor/config.json"
if [ ! -f "$CFG" ]; then
  echo
  echo "==> Dados do Telegram (digite aqui no servidor, não mande para ninguém)"
  exec 3</dev/tty
  read -r -p "Token do bot (do @BotFather): " TOKEN <&3
  read -r -p "Seu ID do Telegram (do @userinfobot; vários separados por vírgula): " USERS <&3
  read -r -p "api_id (my.telegram.org): " APIID <&3
  read -r -p "api_hash (my.telegram.org): " APIHASH <&3
  read -r -p "Quantos vídeos ao mesmo tempo? [1 ou 2] (Enter = 2): " SIM <&3
  exec 3<&-
  SIM=${SIM:-2}
  TOKEN="$TOKEN" USERS="$USERS" APIID="$APIID" APIHASH="$APIHASH" SIM="$SIM" CFG="$CFG" \
  python3 - <<'PY'
import json, os
users = [int(u) for u in os.environ["USERS"].replace(" ", "").split(",") if u]
cfg = {"api_id": int(os.environ["APIID"].strip()), "api_hash": os.environ["APIHASH"].strip(),
       "bot_token": os.environ["TOKEN"].strip(), "usuarios": users,
       "simultaneos": max(1, min(2, int(os.environ["SIM"] or 2)))}
open(os.environ["CFG"], "w").write(json.dumps(cfg, indent=2))
PY
  chmod 600 "$CFG"
else
  echo "==> Configuração do Telegram já existe (mantida)."
fi

echo "==> Ligando o serviço (liga sozinho quando o servidor reinicia)…"
cat > /etc/systemd/system/$SERVICE.service <<EOF
[Unit]
Description=Dark Editor - bot do Telegram
After=network-online.target
Wants=network-online.target

[Service]
WorkingDirectory=$DIR
ExecStart=$DIR/venv/bin/python $DIR/servidor/bot.py
Restart=always
RestartSec=5
Nice=5
Environment=PYTHONUNBUFFERED=1

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable -q $SERVICE
systemctl restart $SERVICE
sleep 6
if systemctl is-active -q $SERVICE; then
  echo
  echo "✅ Pronto! O bot está ligado. Abra o Telegram: ele te mandou uma mensagem."
  echo "   Ver o que está acontecendo:  journalctl -u $SERVICE -f"
else
  echo "❌ O bot não ligou. Veja o erro com:  journalctl -u $SERVICE -n 40"
fi
