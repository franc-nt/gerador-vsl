#!/bin/bash
# Setup inicial do Gerador de VSL

set -euo pipefail

GERADOR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$GERADOR_DIR"

echo "🎬 Gerador de VSL — Setup"
echo "========================="
echo ""

# 1. Node
echo "1️⃣  Verificando Node.js..."
if ! command -v node >/dev/null 2>&1; then
  echo "   ❌ Node.js não encontrado. Instale em https://nodejs.org/"
  exit 1
fi
echo "   ✅ $(node --version)"

# 2. Python
echo ""
echo "2️⃣  Verificando Python 3..."
if ! command -v python3 >/dev/null 2>&1; then
  echo "   ❌ Python 3 não encontrado. Instale Python 3.8+."
  exit 1
fi
echo "   ✅ $(python3 --version)"

# 3. ffmpeg / ffprobe
echo ""
echo "3️⃣  Verificando ffmpeg / ffprobe..."
if ! command -v ffmpeg >/dev/null 2>&1 || ! command -v ffprobe >/dev/null 2>&1; then
  echo "   ❌ ffmpeg/ffprobe não encontrados."
  echo "      Instale com: sudo apt-get install -y ffmpeg"
  exit 1
fi
echo "   ✅ ffmpeg disponível"

# 4. Python venv + dependências
echo ""
echo "4️⃣  Configurando venv Python..."
if [ ! -d "venv" ]; then
  python3 -m venv venv
  echo "   ✅ venv criado"
fi
# shellcheck disable=SC1091
source venv/bin/activate
pip install --quiet --upgrade pip
pip install --quiet openai
deactivate
echo "   ✅ Dependências Python instaladas (openai)"

# 5. Dependências Node (Remotion)
echo ""
echo "5️⃣  Instalando dependências do Remotion..."
cd remotion
if [ ! -d node_modules ]; then
  npm install --silent
fi
cd "$GERADOR_DIR"
echo "   ✅ node_modules pronto"

# 6. .env
echo ""
echo "6️⃣  Arquivo .env..."
if [ ! -f ".env" ]; then
  cp .env.example .env
  echo "   ⚠️  .env criado a partir do template. EDITE com sua chave OpenAI:"
  echo "      nano $GERADOR_DIR/.env"
else
  echo "   ✅ .env já existe"
fi

echo ""
echo "✅ Setup concluído!"
echo ""
echo "Próximos passos:"
echo "  1. Edite $GERADOR_DIR/.env com sua chave OpenAI (se ainda não fez)"
echo "  2. Crie a pasta do seu projeto e coloque o áudio dentro:"
echo "        mkdir -p projetos/meu_projeto/v1"
echo "        cp /caminho/audio.mp3 projetos/meu_projeto/v1/"
echo "  3. Gere a VSL:"
echo "        ./gera_vsl.sh projetos/meu_projeto/v1/audio.mp3"
echo ""
