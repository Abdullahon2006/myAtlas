# myatlas Launch Video (Remotion)

Source project for [`docs/media/myatlas-launch.mp4`](../docs/media/myatlas-launch.mp4) and [`docs/media/myatlas-launch.gif`](../docs/media/myatlas-launch.gif). All on-screen strings and assets are documented in [`facts.md`](facts.md).

## Re-render

```sh
cd video
pnpm install
mkdir -p public/screenshots && cp ../docs/screenshots/*.png public/screenshots/
pnpm exec remotion render MyAtlasLaunch ../docs/media/myatlas-launch.mp4 --codec=h264 --crf=18
```

Generate the README GIF (12 fps, < 5 MB):

```sh
ffmpeg -y -i docs/media/myatlas-launch.mp4 \
  -vf "fps=12,scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=112:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" \
  docs/media/myatlas-launch.gif
```
