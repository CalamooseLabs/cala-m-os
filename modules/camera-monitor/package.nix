# The kiosk program: ./app/camera_monitor.py (standard library only) with the page it
# serves to its own browser. The unit tests run in the build.
{
  lib,
  stdenvNoCC,
  makeWrapper,
  python3,
  chromium,
  pipewire,
  wireplumber,
  systemd,
}:
stdenvNoCC.mkDerivation {
  pname = "camera-monitor";
  version = "1.0.0";
  src = ./app;

  nativeBuildInputs = [makeWrapper];
  nativeCheckInputs = [python3];
  dontBuild = true;

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    python3 -m unittest -v
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm444 -t $out/share/camera-monitor camera_monitor.py index.html
    makeWrapper ${python3.interpreter} $out/bin/camera-monitor \
      --add-flags "-I $out/share/camera-monitor/camera_monitor.py" \
      --prefix PATH : ${lib.makeBinPath [chromium pipewire wireplumber systemd]}
    runHook postInstall
  '';

  meta = {
    description = "Touch-screen picture and sound monitor for the UniFi Protect camera wall";
    mainProgram = "camera-monitor";
    platforms = lib.platforms.linux;
  };
}
