# The kernel's own intel-hid driver with one change (./power-button-release.patch):
# it says when the power button is let go. On a Surface Go 3 the stock driver
# reports every push as an instant tap, so no program can tell a press from a hold.
#
# Only this one module is compiled (seconds), from the source of the kernel in use;
# it installs to updates/, which depmod prefers over the copy that ships with the
# kernel. When a new kernel changes these lines the patch stops applying and the
# build fails, rather than quietly losing the hold.
{
  lib,
  stdenv,
  kernel,
  kernelModuleMakeFlags,
}:
stdenv.mkDerivation {
  pname = "intel-hid-power-release";
  inherit (kernel) version src;

  # Two files out of the whole kernel tarball.
  unpackPhase = ''
    runHook preUnpack
    mkdir source
    tar -xf $src -C source --strip-components=1 --wildcards \
      '*/drivers/platform/x86/intel/hid.c' \
      '*/drivers/platform/x86/dual_accel_detect.h'
    cd source
    runHook postUnpack
  '';

  patches = [./power-button-release.patch];

  hardeningDisable = ["pic"];
  nativeBuildInputs = kernel.moduleBuildDependencies;

  buildPhase = ''
    runHook preBuild
    cd drivers/platform/x86/intel
    printf 'obj-m := intel-hid.o\nintel-hid-y := hid.o\n' > Kbuild
    make -C ${kernel.dev}/lib/modules/${kernel.modDirVersion}/build M=$PWD \
      ${lib.escapeShellArgs kernelModuleMakeFlags} modules
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm444 -t $out/lib/modules/${kernel.modDirVersion}/updates intel-hid.ko
    runHook postInstall
  '';

  meta = {
    description = "intel-hid with real power-button releases, for the Surface Go 3";
    license = lib.licenses.gpl2Plus;
    platforms = ["x86_64-linux"];
  };
}
