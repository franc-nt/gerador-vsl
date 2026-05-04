import React, { useMemo } from 'react';
import { useCurrentFrame, useVideoConfig, spring } from 'remotion';
import { Caption } from './types';

interface CaptionsProps {
  captions: Caption[];
}

type Token = { text: string; fromMs: number; toMs: number };
type Page = { startMs: number; durationMs: number; tokens: Token[] };

// Estilo Hormozi / TikTok: 1-3 palavras por página, ritmo rápido
const MAX_WORDS_PER_PAGE = 3;
const MAX_PAGE_DURATION_MS = 1400;
const PAUSE_BREAK_MS = 250;
const MIN_PAGE_DURATION_MS = 350;

// Palavras-chave que recebem destaque especial (ênfase emocional)
const POWER_WORDS = new Set([
  'grátis', 'gratis', 'gratuito', 'zero', 'nada', 'free',
  'dinheiro', 'lucro', 'lucrar', 'ganhar', 'ganha', 'ganhe', 'renda',
  'segredo', 'segredos', 'revelar', 'descobrir', 'descoberta',
  'rápido', 'rapido', 'agora', 'hoje', 'imediato', 'instante',
  'nunca', 'jamais', 'sempre', 'tudo', 'todo', 'toda',
  'erro', 'erros', 'problema', 'perigo', 'cuidado', 'atenção', 'atencao',
  'exclusivo', 'único', 'unico', 'melhor', 'garantido', 'garantia',
  'fortuna', 'milhões', 'milhoes', 'mil', 'reais',
  'ia', 'inteligência', 'inteligencia', 'automático', 'automatico',
  'cliente', 'clientes', 'negócio', 'negocio',
]);

function isPowerWord(text: string): boolean {
  const clean = text.toLowerCase().replace(/[.,!?;:()"']/g, '').trim();
  return POWER_WORDS.has(clean);
}

function buildPages(captions: Caption[]): Page[] {
  const pages: Page[] = [];
  let currentTokens: Token[] = [];
  let currentStart = 0;

  const flush = (lastEndMs: number) => {
    if (currentTokens.length === 0) return;
    pages.push({
      startMs: currentStart,
      durationMs: Math.max(lastEndMs - currentStart, MIN_PAGE_DURATION_MS),
      tokens: currentTokens,
    });
    currentTokens = [];
  };

  captions.forEach((cap) => {
    const token: Token = { text: cap.text, fromMs: cap.startMs, toMs: cap.endMs };

    if (currentTokens.length === 0) {
      currentStart = cap.startMs;
      currentTokens.push(token);
      return;
    }

    const lastToken = currentTokens[currentTokens.length - 1];
    const pause = cap.startMs - lastToken.toMs;
    const currentDuration = cap.endMs - currentStart;

    const shouldBreak =
      currentTokens.length >= MAX_WORDS_PER_PAGE ||
      currentDuration > MAX_PAGE_DURATION_MS ||
      pause > PAUSE_BREAK_MS;

    if (shouldBreak) {
      flush(lastToken.toMs);
      currentStart = cap.startMs;
      currentTokens.push(token);
    } else {
      currentTokens.push(token);
    }
  });

  if (currentTokens.length > 0) {
    flush(currentTokens[currentTokens.length - 1].toMs);
  }

  // Estende duração de cada página até o início da próxima (sem "buracos")
  for (let i = 0; i < pages.length - 1; i++) {
    pages[i].durationMs = pages[i + 1].startMs - pages[i].startMs;
  }

  return pages;
}

export const Captions: React.FC<CaptionsProps> = ({ captions }) => {
  const frame = useCurrentFrame();
  const { fps } = useVideoConfig();

  const timeMs = (frame / fps) * 1000;

  const pages = useMemo(() => buildPages(captions), [captions]);

  const currentPage = useMemo(() => {
    return pages.find(
      (page) => timeMs >= page.startMs && timeMs < page.startMs + page.durationMs
    );
  }, [pages, timeMs]);

  if (!currentPage || currentPage.tokens.length === 0) {
    return null;
  }

  // Auto-scale: se houver palavra longa na página, reduz a fonte base
  // pra não passar da largura do vídeo (1080 - 120 de padding ≈ 960px).
  // Heurística empírica baseada em char * px_por_char (~0.55x da fontSize para 900 weight uppercase).
  const longestWord = Math.max(
    ...currentPage.tokens.map((t) => t.text.length)
  );
  let baseSize: number;
  if (longestWord >= 14) baseSize = 72;
  else if (longestWord >= 12) baseSize = 84;
  else if (longestWord >= 10) baseSize = 96;
  else baseSize = 104;

  // Paleta Hormozi — cores vivas, alto contraste
  const BASE_COLOR = '#FFFFFF';       // branco puro (palavra normal não falada)
  const ACTIVE_COLOR = '#FFEB3B';     // amarelo vibrante (palavra atual)
  const POWER_COLOR = '#00E676';      // verde limão (power word ativa)
  const POWER_BASE_COLOR = '#FFEB3B'; // amarelo (power word já dita)

  const STROKE = `
    -4px -4px 0 #000,
    4px -4px 0 #000,
    -4px 4px 0 #000,
    4px 4px 0 #000,
    -4px 0 0 #000,
    4px 0 0 #000,
    0 -4px 0 #000,
    0 4px 0 #000,
    0 0 12px rgba(0,0,0,0.95)
  `;

  return (
    <div
      style={{
        position: 'absolute',
        top: 0,
        left: 0,
        right: 0,
        bottom: 0,
        zIndex: 10,
      }}
    >
      <div
        style={{
          position: 'absolute',
          top: '35%',
          left: '60px',
          right: '60px',
          transform: 'translateY(-50%)',
          display: 'flex',
          flexWrap: 'wrap',
          justifyContent: 'center',
          alignItems: 'center',
          gap: '48px',
          lineHeight: 1.15,
        }}
      >
        {currentPage.tokens.map((token, i) => {
          const isActive = timeMs >= token.fromMs && timeMs < token.toMs;
          const isPower = isPowerWord(token.text);

          // Bounce curto quando a palavra é dita
          const bounceProgress = isActive
            ? spring({
                frame: frame - (token.fromMs / 1000) * fps,
                fps,
                config: { damping: 12, mass: 0.4, stiffness: 200 },
                durationInFrames: 8,
              })
            : 0;

          // Cor:
          // - power word ativa: verde limão
          // - power word já dita ou a dizer: amarelo
          // - palavra normal ativa: amarelo
          // - palavra normal não ativa: branco
          let color: string;
          if (isPower) {
            color = isActive ? POWER_COLOR : POWER_BASE_COLOR;
          } else {
            color = isActive ? ACTIVE_COLOR : BASE_COLOR;
          }

          // Power words levemente maiores que o baseSize da página
          const fontSize = isPower ? baseSize + 14 : baseSize;

          const scale = 1 + 0.1 * bounceProgress;

          return (
            <span
              key={i}
              style={{
                display: 'inline-block',
                fontSize: `${fontSize}px`,
                fontWeight: 900,
                fontFamily:
                  '"Inter", "Poppins", "Montserrat", "Helvetica Neue", Arial, sans-serif',
                letterSpacing: '0.01em',
                color,
                textTransform: 'uppercase',
                textShadow: STROKE,
                padding: '0 12px',
                transform: `scale(${scale})`,
                transformOrigin: 'center',
                transition: 'color 80ms linear',
              }}
            >
              {token.text}
            </span>
          );
        })}
      </div>
    </div>
  );
};
