#!/usr/bin/env bash
# Dark Editor — instalador do servidor (Ubuntu 22.04/24.04).
# Uso: o Auto Edição (aba Servidor) roda este instalador sozinho por SSH.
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
      case "$(basename "$f")" in config.json|trabalho|sessao_bot*|status.json) continue;; esac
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
  echo '{"bots": [], "usuarios": []}' > "$CFG"
  echo "==> Configure os bots na aba Servidor do Auto Edição."
fi
chmod 600 "$CFG"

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
pkill -f "servidor/bot.py" 2>/dev/null || true   # cópias antigas abertas à mão
sleep 1
systemctl restart $SERVICE
sleep 6
if systemctl is-active -q $SERVICE; then
  echo
  echo "✅ Pronto! O serviço está ligado."
  echo "   Ver o que está acontecendo:  journalctl -u $SERVICE -f"
else
  echo "❌ O bot não ligou. Veja o erro com:  journalctl -u $SERVICE -n 40"
fi
