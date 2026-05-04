// Tipos para captions
export interface Caption {
  text: string;
  startMs: number;
  endMs: number;
  confidence?: number;
}

export interface CaptionsData {
  captions: Caption[];
  meta?: {
    audio_file?: string;
    model?: string;
    language?: string;
  };
}

// Props da composição
export interface VSLProps {
  audioFile: string;
  captionsFile: string;
  durationInFrames: number;
}
