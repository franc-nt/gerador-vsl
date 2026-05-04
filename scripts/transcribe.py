#!/usr/bin/env python3
"""
Transcreve áudio usando OpenAI Whisper API com word-level timestamps.
Salva em captions.json no formato esperado pelo Remotion.

Uso:
    python scripts/transcribe.py --audio caminho/audio.mp3 --output captions.json

Dependências:
    pip install openai
"""

import argparse
import json
import os
import re
import sys
from openai import OpenAI


# Prompt de contexto enviado ao Whisper para enviesar a transcrição (max 224 tokens).
# Ajuda a desambiguar nomes de marca e termos técnicos do seu nicho.
# Edite livremente conforme o conteúdo do seu áudio.
WHISPER_PROMPT = (
    "Transcrição de VSL (Video Sales Letter) em português brasileiro. "
    "Pode conter termos técnicos, nomes de marca, valores em reais (R$), "
    "porcentagens e expressões em inglês."
)


def convert_timestamp_to_ms(timestamp) -> int:
    """Converte timestamp Whisper (float em segundos) para millisegundos."""
    return int(float(timestamp) * 1000)


# Pares de tokens (A, B) que devem virar um único token "A B" ou "A-B".
# Comparação case-insensitive. O token resultante preserva a capitalização
# canônica do valor `joined`. Adicione termos compostos do seu nicho.
COMPOUND_MERGES = [
    # (esquerda, direita, resultado)
    ('low', 'code', 'low-code'),
    ('follow', 'up', 'follow-up'),
    ('qr', 'code', 'QR Code'),
]

# Substituições 1:1 aplicadas token-a-token ao final da normalização.
# Comparação case-insensitive no texto exato do token. Use para corrigir:
#   (a) casing canônico de marcas (ex: 'whatsapp' → 'WhatsApp')
#   (b) erros recorrentes do Whisper que o prompt não desambigua.
TEXT_FIXES = {
    # Exemplos — adapte para o seu nicho:
    # 'whatsapp': 'WhatsApp',
}


def normalize_captions(captions: list) -> list:
    """
    Normaliza tokens do Whisper para corrigir padrões que o prompt não resolve:
    - "R" (+ "" opcional) + número  →  "R$ número" (token único)
    - "R$" + número                  →  "R$ número" (token único)
    - "100" + ""                     →  "100%"
    - número + "00" (centavos)       →  "número,00"
    - dígito + "000" (milhar)        →  "dígito.000"
    - termos compostos (ver COMPOUND_MERGES)
    - casing canônico (ver TEXT_FIXES)
    - tokens vazios remanescentes são removidos

    Retorna nova lista; não muta a entrada.
    """
    compounds = {(a.lower(), b.lower()): joined for a, b, joined in COMPOUND_MERGES}

    result = []
    i = 0
    n = len(captions)
    while i < n:
        cur = dict(captions[i])
        text = cur['text']

        # R + "" + número → "R$ número" (token único de 3→1)
        if text == 'R' and i + 2 < n and captions[i + 1]['text'] == '' and re.fullmatch(r'\d+', captions[i + 2]['text']):
            cur['text'] = f"R$ {captions[i + 2]['text']}"
            cur['endMs'] = captions[i + 2]['endMs']
            i += 3
            result.append(cur)
            continue

        # R + número → "R$ número"
        if text == 'R' and i + 1 < n and re.fullmatch(r'\d+', captions[i + 1]['text']):
            cur['text'] = f"R$ {captions[i + 1]['text']}"
            cur['endMs'] = captions[i + 1]['endMs']
            i += 2
            result.append(cur)
            continue

        # R$ + número → "R$ número"
        if text == 'R$' and i + 1 < n and re.fullmatch(r'[\d.,]+', captions[i + 1]['text']):
            cur['text'] = f"R$ {captions[i + 1]['text']}"
            cur['endMs'] = captions[i + 1]['endMs']
            i += 2
            result.append(cur)
            continue

        # "R$ 97" + "00" → "R$ 97,00"
        m = re.fullmatch(r'R\$ (\d+)', text)
        if m and i + 1 < n and captions[i + 1]['text'] == '00':
            cur['text'] = f"R$ {m.group(1)},00"
            cur['endMs'] = captions[i + 1]['endMs']
            i += 2
            result.append(cur)
            continue

        # 100 + "" → 100%
        if text == '100' and i + 1 < n and captions[i + 1]['text'] == '':
            cur['text'] = '100%'
            cur['endMs'] = captions[i + 1]['endMs']
            i += 2
            result.append(cur)
            continue

        # dígito(s) + "000" → dígito(s).000 (milhar)
        if re.fullmatch(r'\d{1,3}', text) and i + 1 < n and captions[i + 1]['text'] == '000':
            cur['text'] = f"{text}.000"
            cur['endMs'] = captions[i + 1]['endMs']
            i += 2
            result.append(cur)
            continue

        # número + "00" (centavos)
        if re.fullmatch(r'\d+', text) and text != '0' and i + 1 < n and captions[i + 1]['text'] == '00':
            cur['text'] = f"{text},00"
            cur['endMs'] = captions[i + 1]['endMs']
            i += 2
            result.append(cur)
            continue

        # Termos compostos (low-code, QR Code, follow-up, etc)
        if i + 1 < n:
            key = (text.lower(), captions[i + 1]['text'].lower())
            if key in compounds:
                cur['text'] = compounds[key]
                cur['endMs'] = captions[i + 1]['endMs']
                i += 2
                result.append(cur)
                continue

        # Descarta tokens vazios órfãos
        if text == '':
            i += 1
            continue

        # Substituição final (casing + erros recorrentes)
        fix = TEXT_FIXES.get(text.lower())
        if fix:
            cur['text'] = fix

        result.append(cur)
        i += 1

    return result


def transcribe_audio(audio_path: str, openai_api_key: str) -> dict:
    """Transcreve áudio usando OpenAI Whisper API com word-level timestamps."""
    if not os.path.exists(audio_path):
        raise FileNotFoundError(f"Arquivo de áudio não encontrado: {audio_path}")

    if not openai_api_key:
        raise ValueError("OPENAI_API_KEY não definida. Defina a variável de ambiente ou use --api-key")

    client = OpenAI(api_key=openai_api_key)

    print(f"🎙️  Transcreve o áudio: {audio_path}")
    print("⏳ Aguardando resposta da Whisper API...")

    with open(audio_path, 'rb') as audio_file:
        transcript = client.audio.transcriptions.create(
            model="whisper-1",
            file=audio_file,
            response_format="verbose_json",
            timestamp_granularities=["word"],
            language="pt",
            prompt=WHISPER_PROMPT,
        )

    captions = []

    if hasattr(transcript, 'words') and transcript.words:
        for word_obj in transcript.words:
            caption = {
                "text": word_obj.word,
                "startMs": convert_timestamp_to_ms(word_obj.start),
                "endMs": convert_timestamp_to_ms(word_obj.end),
                "confidence": 0.95
            }
            captions.append(caption)
    else:
        print("⚠️  Aviso: Resposta Whisper sem estrutura esperada")
        print(f"   Resposta: {transcript}")
        raise ValueError("Estrutura de resposta Whisper inesperada")

    raw_count = len(captions)
    # Aplica normalização até estabilizar (algumas regras dependem do resultado de outras)
    for _ in range(5):
        new_caps = normalize_captions(captions)
        if len(new_caps) == len(captions):
            captions = new_caps
            break
        captions = new_caps
    print(f"✅ Transcrição concluída: {raw_count} palavras brutas → {len(captions)} após normalização")

    return {
        "captions": captions,
        "meta": {
            "audio_file": audio_path,
            "model": "whisper-1",
            "language": "pt-BR"
        }
    }


def save_captions(captions_data: dict, output_path: str) -> None:
    """Salva captions em JSON e gera transcricao.txt (texto corrido) ao lado."""
    output_dir = os.path.dirname(output_path)
    if output_dir and not os.path.exists(output_dir):
        os.makedirs(output_dir)

    with open(output_path, 'w', encoding='utf-8') as f:
        json.dump(captions_data, f, ensure_ascii=False, indent=2)

    print(f"💾 Captions salvos em: {output_path}")

    txt_path = os.path.join(output_dir or '.', 'transcricao.txt')
    plain_text = ' '.join(c['text'] for c in captions_data['captions'] if c['text'])
    with open(txt_path, 'w', encoding='utf-8') as f:
        f.write(plain_text + '\n')
    print(f"📝 Transcrição em texto salva em: {txt_path}")


def main():
    parser = argparse.ArgumentParser(
        description="Transcreve áudio com word-level timestamps usando Whisper API"
    )
    parser.add_argument('--audio', required=True, help='Caminho do arquivo de áudio (mp3, wav, m4a, etc)')
    parser.add_argument('--output', default='captions.json', help='Caminho do arquivo de saída (padrão: captions.json)')
    parser.add_argument('--api-key', help='Chave OpenAI API (se não definido, usa variável OPENAI_API_KEY)')

    args = parser.parse_args()
    api_key = args.api_key or os.environ.get('OPENAI_API_KEY')

    try:
        captions_data = transcribe_audio(args.audio, api_key)
        save_captions(captions_data, args.output)
        print("\n🎉 Sucesso! Próximo passo: renderizar vídeo com Remotion")
    except FileNotFoundError as e:
        print(f"❌ Erro: {e}", file=sys.stderr)
        sys.exit(1)
    except ValueError as e:
        print(f"❌ Erro: {e}", file=sys.stderr)
        sys.exit(1)
    except Exception as e:
        print(f"❌ Erro inesperado: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == '__main__':
    main()
