# Gerador de VSL

Gera VSL (Video Sales Letter) vertical 1080x1500 a partir de um áudio de narração, com legendas karaokê estilo Hormozi (word-by-word, centralizadas em ~35% da altura, power words destacadas em verde).

Pipeline: **Whisper API** transcreve word-level → **Remotion** renderiza vídeo com legendas sincronizadas → **ffmpeg** opcionalmente acelera o resultado.

## Demo do estilo

- 1080x1500 (vertical, ideal pra Reels/Shorts/TikTok)
- 1–3 palavras por página, ritmo rápido
- Branco → amarelo (palavra ativa) → verde limão (power word ativa)
- Stroke preto grosso pra ler em qualquer fundo
- Auto-scale de fonte pra palavras longas

## Requisitos

- Node.js 18+
- Python 3.8+
- ffmpeg + ffprobe (`sudo apt-get install -y ffmpeg`)
- Chave da OpenAI (Whisper API)

## Setup (1x)

```bash
git clone https://github.com/franc-nt/gerador-vsl.git
cd gerador-vsl
./setup.sh
cp .env.example .env
# edite .env com sua OPENAI_API_KEY
```

## Gerar uma VSL

```bash
# 1. coloque seu áudio em qualquer lugar (recomendado: organizar por projeto)
mkdir -p projetos/meu_cliente/v1
cp /caminho/para/narracao.mp3 projetos/meu_cliente/v1/

# 2. rode o gerador
./gera_vsl.sh projetos/meu_cliente/v1/narracao.mp3
```

O script vai perguntar:

- **Segundos de teste** — vazio = vídeo completo, ou um número (ex: `20`) pra renderizar só os N primeiros segundos enquanto você ajusta o estilo.
- **Aceleração** — vazio = velocidade original, ou um número (ex: `1.5`) pra acelerar o vídeo final via ffmpeg.

Depois que o Whisper transcrever, o script **pausa** pra você revisar o `captions.json` (corrigir palavras que o modelo errou). Aperte ENTER quando terminar.

Saída: `vsl_1.mp4` na mesma pasta do áudio. Próximas execuções geram `vsl_2.mp4`, `vsl_3.mp4`... (nunca sobrescreve).

## Formatos de áudio suportados

`mp3`, `wav`, `m4a`, `aac`, `flac`, `ogg`.

Se o áudio for WAV ou maior que 24MB, ele é convertido automaticamente pra MP3 128k (limite da Whisper API é 25MB). O áudio original continua sendo usado no render — a conversão é só pra transcrição.

## Cache de transcrição

`captions.json` fica na pasta do projeto. Nas próximas execuções do mesmo projeto, é reaproveitado (economiza API). Pra forçar nova transcrição, apague o `captions.json`.

`transcricao.txt` é gerado junto — texto corrido só pra conferência humana, não é lido pelo Remotion.

## Customização

### Estilo das legendas

Edite [remotion/src/Captions.tsx](remotion/src/Captions.tsx):

| Constante | O que controla |
|---|---|
| `BASE_COLOR` / `ACTIVE_COLOR` / `POWER_COLOR` | Paleta de cores |
| `MAX_WORDS_PER_PAGE` | Palavras por página (default 3) |
| `MAX_PAGE_DURATION_MS` | Duração máxima por página |
| `PAUSE_BREAK_MS` | Pausa que força quebra de página |
| `POWER_WORDS` | Set de palavras com destaque especial |

### Prompt e correções do Whisper

Edite [scripts/transcribe.py](scripts/transcribe.py):

- `WHISPER_PROMPT` — contexto enviado ao Whisper pra enviesar a transcrição (nomes de marca, jargão técnico do seu nicho).
- `COMPOUND_MERGES` — pares de tokens que viram um só (`('low', 'code', 'low-code')`).
- `TEXT_FIXES` — substituições 1:1 pra corrigir casing ou erros recorrentes do Whisper.

## Estrutura

```
gerador-vsl/
├── gera_vsl.sh             ← orquestrador único do pipeline
├── setup.sh                ← instala dependências (1x)
├── .env.example            ← template (copie pra .env e preencha)
├── scripts/transcribe.py   ← Whisper API → captions.json + transcricao.txt
└── remotion/
    ├── src/
    │   ├── index.tsx       ← composition root (1080x1500, 30fps)
    │   ├── VSL.tsx         ← carrega audio + captions
    │   ├── Captions.tsx    ← estilo Hormozi (paginação, cores, power words)
    │   └── types.ts
    ├── package.json        ← Remotion 4.0.448 (versões pinadas)
    └── tsconfig.json
```

## Como funciona o pipeline

```
gera_vsl.sh
 ├─ ffmpeg              (se WAV ou >24MB)  → converte pra MP3 128k
 ├─ transcribe.py       (se sem cache)     → captions.json + transcricao.txt
 ├─ pausa interativa    revisão manual do captions.json
 ├─ stage               copia audio + captions pra remotion/public/
 ├─ remotion render     com --props='{durationInFrames: N}' dinâmico
 ├─ ffmpeg atempo       (se aceleração != 1) → setpts no vídeo + atempo no áudio
 └─ mv                  → vsl_<N>.mp4 incremental na pasta do projeto
```

A duração é passada via `--props` e lida pelo `calculateMetadata` no `index.tsx`, então o vídeo nunca tem duração hardcoded.

## Notas

- Os assets em `remotion/public/` são staging — o script sobrescreve a cada run. Não edite manualmente.
- Versões do Remotion pinadas em `4.0.448`. Mexer nisso quebra a API do `Config` — alinhe `@remotion/cli`, `@remotion/captions` e `remotion` na mesma versão.
- O áudio do render é o original (qualidade máxima). O MP3 convertido é só pra Whisper.

## Licença

MIT
