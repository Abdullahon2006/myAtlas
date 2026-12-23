import { Composition } from "remotion";
import { MyAtlasLaunch } from "./MyAtlasLaunch";

export const MyComposition = () => {
  return (
    <Composition
      id="MyAtlasLaunch"
      component={MyAtlasLaunch}
      durationInFrames={615}
      fps={30}
      width={1920}
      height={1080}
    />
  );
};
