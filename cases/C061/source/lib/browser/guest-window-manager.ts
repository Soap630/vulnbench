export function openGuestWindow({
  embedder,
  guest,
  referrer,
  disposition,
  postData,
  overrideBrowserWindowOptions,
  windowOpenArgs,
  outlivesOpener,
  createWindow
}: {
  embedder: WebContents;
  guest?: WebContents;
  referrer: Referrer;
  disposition: string;
  postData?: PostData;
  overrideBrowserWindowOptions?: BrowserWindowConstructorOptions;
  windowOpenArgs: WindowOpenArgs;
  outlivesOpener: boolean;
  createWindow?: Electron.CreateWindowFunction;
}): void {
  const { url, frameName, features } = windowOpenArgs;
  const { options: parsedOptions } = parseFeatures(features);
  const browserWindowOptions = {
    show: true,
    width: 800,
    height: 600,
    ...parsedOptions,
    ...overrideBrowserWindowOptions
  };

  if (createWindow) {
    const webContents = createWindow({
      webContents: guest,
      ...browserWindowOptions
    });


    return;
  }

}
