import React, { useEffect, useState } from 'react';
import { Audio, staticFile } from 'remotion';
import { Captions } from './Captions';
import { CaptionsData, VSLProps, Caption } from './types';

export const VSL: React.FC<VSLProps> = ({
  audioFile = 'audio.mp3',
  captionsFile = 'captions.json',
}) => {
  const [captions, setCaptions] = useState<Caption[]>([]);
  const [error, setError] = useState<string | null>(null);

  // Carregar captions do arquivo JSON
  useEffect(() => {
    const loadCaptions = async () => {
      try {
        const response = await fetch(staticFile(captionsFile));
        if (!response.ok) {
          throw new Error(`Erro ao carregar ${captionsFile}: ${response.status}`);
        }
        const data: CaptionsData = await response.json();
        setCaptions(data.captions || []);
      } catch (err) {
        const message = err instanceof Error ? err.message : String(err);
        setError(message);
        console.error('Erro carregando captions:', message);
      }
    };

    loadCaptions();
  }, [captionsFile]);

  if (error) {
    return (
      <div
        style={{
          width: '100%',
          height: '100%',
          backgroundColor: '#fff',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          color: '#f00',
          fontSize: '24px',
          padding: '40px',
          textAlign: 'center',
        }}
      >
        <div>
          <p>❌ Erro ao carregar legendas:</p>
          <p style={{ fontSize: '18px', marginTop: '10px' }}>{error}</p>
        </div>
      </div>
    );
  }

  if (captions.length === 0) {
    return (
      <div
        style={{
          width: '100%',
          height: '100%',
          backgroundColor: '#fff',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          color: '#999',
          fontSize: '24px',
        }}
      >
        ⏳ Carregando legendas...
      </div>
    );
  }

  return (
    <div
      style={{
        width: '100%',
        height: '100%',
        backgroundColor: '#ffffff', // Fundo branco
        position: 'relative',
        overflow: 'hidden',
      }}
    >
      {/* Áudio sincronizado */}
      <Audio src={staticFile(audioFile)} />

      {/* Legendas com karaokê */}
      <Captions captions={captions} />
    </div>
  );
};
