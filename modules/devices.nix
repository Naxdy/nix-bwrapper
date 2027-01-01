{ config, lib, ... }:
let
  cfg = config.devices;

  devBind = path: "--dev-bind-try \"${path}\" \"${path}\"";

  # Mirrors Flatpak's --device=dri device list.
  driDevices = [
    "/dev/dri"
    "/dev/udmabuf"
    # mali
    "/dev/mali"
    "/dev/mali0"
    "/dev/umplock"
    # nvidia
    "/dev/nvidiactl"
    "/dev/nvidia-modeset"
    # nvidia OpenCL/CUDA
    "/dev/nvidia-uvm"
    "/dev/nvidia-uvm-tools"
    # AMD ROCm/OpenCL
    "/dev/kfd"
  ]
  ++ map (i: "/dev/nvidia${toString i}") (lib.range 0 19);
in
{
  options.devices = {
    all = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to bind the entire host `/dev` into the sandbox using `--dev-bind /dev /dev`.

        When disabled, only the basic device nodes provided by bubblewrap are available,
        plus any devices enabled through the other `devices.*` options.
      '';
    };
    dri = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to bind GPU devices for rendering and compute into the sandbox, mirroring Flatpak's
        `--device=dri`: `/dev/dri`, `/dev/udmabuf`, `/dev/nvidia*`, `/dev/kfd`, and Mali devices.
      '';
    };
    input = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to bind `/dev/input` into the sandbox";
    };
    uinput = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to bind `/dev/uinput` into the sandbox, allowing the application to create virtual input devices";
    };
    usb = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to bind `/dev/bus/usb` into the sandbox";
    };
    kvm = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to bind `/dev/kvm` into the sandbox for hardware-accelerated virtualization";
    };
    shm = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to bind the host's `/dev/shm` into the sandbox.

        When disabled, the sandbox keeps its own private `/dev/shm` directory.
      '';
    };
    extra = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "/dev/snd" ];
      description = ''
        Additional device paths on the host to bind into the sandbox at the same path. Missing paths
        are ignored.
      '';
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.all {
      fhsenv.bwrap.additionalArgs = [
        "--dev-bind /dev /dev"
      ];
    })
    (lib.mkIf (!cfg.all) {
      fhsenv.bwrap.additionalArgs =
        (lib.optionals cfg.dri (map devBind driDevices))
        ++ (lib.optional cfg.input (devBind "/dev/input"))
        ++ (lib.optional cfg.uinput (devBind "/dev/uinput"))
        ++ (lib.optional cfg.usb (devBind "/dev/bus/usb"))
        ++ (lib.optional cfg.kvm (devBind "/dev/kvm"))
        ++ (lib.optional cfg.shm "--bind-try /dev/shm /dev/shm")
        ++ (map devBind cfg.extra);
    })
  ];
}
