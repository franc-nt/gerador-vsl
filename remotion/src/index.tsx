import { registerRoot, Composition } from 'remotion';
import { VSL } from './VSL';
import { VSLProps } from './types';

const defaultProps: VSLProps = {
  audioFile: 'audio.mp3',
  captionsFile: 'captions.json',
  durationInFrames: 600,
};

const RemotionRoot = () => {
  return (
    <Composition
      id="VSL"
      component={VSL}
      durationInFrames={defaultProps.durationInFrames}
      fps={30}
      width={1080}
      height={1500}
      defaultProps={defaultProps}
      calculateMetadata={({ props }) => ({
        durationInFrames: props.durationInFrames,
      })}
    />
  );
};

registerRoot(RemotionRoot);
