#!/bin/bash
# Gerador de VSL — orquestrador único
# Uso:
#   ./gera_vsl.sh <caminho/do/audio>
#
# Exemplo:
#   ./gera_vsl.sh projetos/meu_cliente/v1/audio.mp3

set -euo pipefail

GERADOR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# ----------------------------------------------------------------------------
# 1. Validar argumento
# ----------------------------------------------------------------------------
if [ $# -lt 1 ]; then
  echo "Uso: $0 <caminho/do/audio>"
  echo ""
  echo "Exemplo:"
  echo "  $0 projetos/meu_cliente/v1/audio.mp3"
  echo ""
  echo "Formatos suportados: mp3, wav, m4a, aac, flac, ogg"
  exit 1
fi

AUDIO_ARG="$1"
if [ ! -f "$AUDIO_ARG" ]; then
  echo "❌ Arquivo de áudio não encontrado: $AUDIO_ARG"
  exit 1
fi

AUDIO_ABS="$(realpath "$AUDIO_ARG")"
PROJETO_DIR="$(dirname "$AUDIO_ABS")"
AUDIO_BASENAME="$(basename "$AUDIO_ABS")"

echo "========================================"
echo "🎬 Gerador de VSL"
echo "========================================"
echo "Áudio:   $AUDIO_ABS"
echo "Projeto: $PROJETO_DIR"
echo ""

# ----------------------------------------------------------------------------
# 2. Perguntas interativas
# ----------------------------------------------------------------------------
read -r -p "Segundos de teste (vazio = vídeo completo): " TEST_SECONDS
read -r -p "Aceleração do vídeo (vazio = 1.0, ex: 1.5): " SPEED
echo ""

# Normalizar/validar
if [ -n "$TEST_SECONDS" ]; then
  if ! [[ "$TEST_SECONDS" =~ ^[0-9]+$ ]] || [ "$TEST_SECONDS" -le 0 ]; then
    echo "❌ Segundos de teste deve ser um inteiro positivo."
    exit 1
  fi
fi
if [ -n "$SPEED" ]; then
  if ! [[ "$SPEED" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
    echo "❌ Aceleração deve ser um número (ex: 1.5, 2, 0.9)."
    exit 1
  fi
fi

# ----------------------------------------------------------------------------
# 3. Carregar .env (OPENAI_API_KEY)
# ----------------------------------------------------------------------------
if [ -f "$GERADOR_DIR/.env" ]; then
  set -a
  # shellcheck disable=SC1091
  source "$GERADOR_DIR/.env"
  set +a
fi

if [ -z "${OPENAI_API_KEY:-}" ]; then
  echo "❌ OPENAI_API_KEY não encontrada."
  echo "   Copie .env.example para .env e preencha com sua chave:"
  echo "      cp $GERADOR_DIR/.env.example $GERADOR_DIR/.env"
  exit 1
fi

# ----------------------------------------------------------------------------
# 4. Dependências básicas
# ----------------------------------------------------------------------------
for cmd in ffmpeg ffprobe python3 node npm; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "❌ Comando '$cmd' não encontrado no PATH."
    echo "   Rode ./setup.sh primeiro."
    exit 1
  fi
done

if [ ! -d "$GERADOR_DIR/venv" ]; then
  echo "❌ venv não encontrado. Rode ./setup.sh primeiro."
  exit 1
fi

if [ ! -d "$GERADOR_DIR/remotion/node_modules" ]; then
  echo "❌ remotion/node_modules não encontrado. Rode ./setup.sh primeiro."
  exit 1
fi

# ----------------------------------------------------------------------------
# 5. Garantir áudio ≤ 24MB e formato aceito pela Whisper API
#    - Se arquivo > 24MB OU for WAV, converte para MP3 128k na pasta do projeto.
# ----------------------------------------------------------------------------
AUDIO_PARA_WHISPER="$AUDIO_ABS"
SIZE_BYTES="$(stat -c%s "$AUDIO_ABS")"
MAX_WHISPER_BYTES=24000000  # margem de segurança < 25MB
EXT_LOWER="$(echo "${AUDIO_ABS##*.}" | tr '[:upper:]' '[:lower:]')"

if [ "$SIZE_BYTES" -gt "$MAX_WHISPER_BYTES" ] || [ "$EXT_LOWER" = "wav" ]; then
  AUDIO_PARA_WHISPER="$PROJETO_DIR/audio.mp3"
  if [ ! -f "$AUDIO_PARA_WHISPER" ] || [ "$AUDIO_ABS" -nt "$AUDIO_PARA_WHISPER" ]; then
    echo "🔄 Convertendo áudio para MP3 128k (limite Whisper 25MB)..."
    ffmpeg -y -loglevel error -i "$AUDIO_ABS" -b:a 128k "$AUDIO_PARA_WHISPER"
    echo "   ✅ $AUDIO_PARA_WHISPER"
  else
    echo "✅ Reusando $AUDIO_PARA_WHISPER (já convertido)"
  fi
  echo ""
fi

# ----------------------------------------------------------------------------
# 6. Transcrever (se captions.json não existir na pasta do projeto)
# ----------------------------------------------------------------------------
CAPTIONS_PATH="$PROJETO_DIR/captions.json"

if [ ! -f "$CAPTIONS_PATH" ]; then
  echo "🎙️  Transcrevendo áudio via Whisper API..."
  # shellcheck disable=SC1091
  source "$GERADOR_DIR/venv/bin/activate"
  python "$GERADOR_DIR/scripts/transcribe.py" \
    --audio "$AUDIO_PARA_WHISPER" \
    --output "$CAPTIONS_PATH"
  deactivate
  echo ""
  echo "📝 Transcrição salva em:"
  echo "   $CAPTIONS_PATH        (word-level, usado no render)"
  echo "   $PROJETO_DIR/transcricao.txt   (texto corrido, só pra conferência)"
  echo ""
  echo "   Revise o captions.json agora (corrigir palavras erradas, etc)."
  echo "   Quando terminar, pressione ENTER para continuar o render."
  read -r -p "   > "
  echo ""
else
  echo "✅ Reusando captions.json existente ($CAPTIONS_PATH)"
  echo ""
fi

# ----------------------------------------------------------------------------
# 7. Calcular duração em frames
# ----------------------------------------------------------------------------
FPS=30
if [ -n "$TEST_SECONDS" ]; then
  DURATION_FRAMES=$(( TEST_SECONDS * FPS ))
  echo "⏱  Modo teste: $TEST_SECONDS s ($DURATION_FRAMES frames @ ${FPS}fps)"
else
  DUR_SEC="$(ffprobe -v quiet -show_entries format=duration -of csv=p=0 "$AUDIO_ABS")"
  DURATION_FRAMES="$(python3 -c "import math; print(math.ceil(${DUR_SEC} * ${FPS}))")"
  echo "⏱  Duração completa: ${DUR_SEC}s ($DURATION_FRAMES frames @ ${FPS}fps)"
fi
echo ""

# ----------------------------------------------------------------------------
# 8. Staging: copiar áudio + captions para remotion/public/
#    (Remotion lê de public/ via staticFile)
# ----------------------------------------------------------------------------
PUBLIC_DIR="$GERADOR_DIR/remotion/public"
mkdir -p "$PUBLIC_DIR"
# Limpa áudios antigos pra evitar confusão
rm -f "$PUBLIC_DIR"/audio.*

AUDIO_PUBLIC_NAME="audio.$EXT_LOWER"
cp "$AUDIO_ABS" "$PUBLIC_DIR/$AUDIO_PUBLIC_NAME"
cp "$CAPTIONS_PATH" "$PUBLIC_DIR/captions.json"

# ----------------------------------------------------------------------------
# 9. Render com Remotion (props via --props)
# ----------------------------------------------------------------------------
cd "$GERADOR_DIR/remotion"
OUT_DIR="$GERADOR_DIR/remotion/out"
mkdir -p "$OUT_DIR"
TMP_OUT="$OUT_DIR/VSL.mp4"
rm -f "$TMP_OUT"

PROPS_JSON="$(printf '{"audioFile":"%s","captionsFile":"captions.json","durationInFrames":%d}' \
  "$AUDIO_PUBLIC_NAME" "$DURATION_FRAMES")"

echo "🎬 Renderizando com Remotion..."
echo "   props: $PROPS_JSON"
npx remotion render src/index.tsx VSL "$TMP_OUT" \
  --codec h264 \
  --quality 90 \
  --props="$PROPS_JSON"

if [ ! -f "$TMP_OUT" ]; then
  echo "❌ Render falhou: $TMP_OUT não existe"
  exit 1
fi
echo ""

# ----------------------------------------------------------------------------
# 10. Aceleração opcional via ffmpeg (atempo + setpts)
# ----------------------------------------------------------------------------
FINAL_SRC="$TMP_OUT"
if [ -n "$SPEED" ] && [ "$SPEED" != "1" ] && [ "$SPEED" != "1.0" ]; then
  ACCEL_OUT="$OUT_DIR/VSL_speed.mp4"
  PTS="$(python3 -c "print(1/${SPEED})")"
  echo "⚡ Acelerando vídeo ${SPEED}x..."
  ffmpeg -y -loglevel error -i "$TMP_OUT" \
    -filter_complex "[0:v]setpts=${PTS}*PTS[v];[0:a]atempo=${SPEED}[a]" \
    -map "[v]" -map "[a]" -c:v libx264 -preset fast -crf 20 "$ACCEL_OUT"
  FINAL_SRC="$ACCEL_OUT"
  echo ""
fi

# ----------------------------------------------------------------------------
# 11. Nome incremental: vsl_1.mp4, vsl_2.mp4, ...
# ----------------------------------------------------------------------------
N=1
while [ -f "$PROJETO_DIR/vsl_${N}.mp4" ]; do
  N=$((N + 1))
done
FINAL_DEST="$PROJETO_DIR/vsl_${N}.mp4"
mv "$FINAL_SRC" "$FINAL_DEST"

# ----------------------------------------------------------------------------
# 12. Relatório final
# ----------------------------------------------------------------------------
SIZE_MB="$(du -m "$FINAL_DEST" | cut -f1)"
DUR_FINAL="$(ffprobe -v quiet -show_entries format=duration -of csv=p=0 "$FINAL_DEST")"

echo "========================================"
echo "✅ Concluído!"
echo "========================================"
echo "📁 Vídeo:    $FINAL_DEST"
echo "📏 Tamanho:  ${SIZE_MB}MB"
echo "⏱  Duração:  ${DUR_FINAL}s"
echo ""
