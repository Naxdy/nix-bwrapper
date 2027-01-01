{
  bashInteractive,
  callPackage,
  mkBwrapper,
  testers,
}:
let
  devshellProbe = pname: callPackage ./probe.nix { inherit pname; };

  mkProbe =
    name: devices:
    mkBwrapper {
      app = {
        package = devshellProbe "devices-${name}-probe";
        runScript = "devshell-probe";
        # the probe needs `bash` within the FHS environment
        addPkgs = [ bashInteractive ];
      };
      inherit devices;
    };

  wrappers = {
    default = mkProbe "default" { };
    selected = mkProbe "selected" {
      dri = true;
      input = true;
      uinput = true;
      usb = true;
      kvm = true;
      shm = true;
      extra = [ "/dev/bwrapper-test-extra" ];
    };
    all = mkProbe "all" { all = true; };
  };

  selectedPaths = [
    "/dev/dri/bwrapper-test"
    "/dev/input/bwrapper-test"
    "/dev/uinput"
    "/dev/bus/usb/bwrapper-test"
    "/dev/kvm"
    "/dev/shm/bwrapper-test"
    "/dev/bwrapper-test-extra"
  ];

  unrequestedPath = "/dev/bwrapper-test-unrequested";
in
testers.runNixOSTest {
  name = "nix-bwrapper-devices";

  nodes.machine =
    { ... }:
    {
      environment.systemPackages = builtins.attrValues wrappers;
    };

  testScript =
    # python
    ''
      import shlex

      selected = [
        ${builtins.concatStringsSep ",\n  " (map (p: ''"${p}"'') selectedPaths)}
      ]
      unrequested = "${unrequestedPath}"

      def probe(wrapper, cmd):
          return machine.succeed(
              "cd / && XDG_RUNTIME_DIR=/run/user/0 %s -c %s"
              % (wrapper, shlex.quote(cmd)))

      def assertAllPresent(wrapper, paths):
          out = probe(
              wrapper,
              "for p in %s; do test -e \"$p\" || { echo MISSING:$p; exit 1; }; done; echo ALL-PRESENT"
              % " ".join(paths))
          t.assertIn("ALL-PRESENT", out, "%s should bind %s" % (wrapper, paths))

      def presentPaths(wrapper, paths):
          out = probe(
              wrapper,
              "for p in %s; do if [ -e \"$p\" ]; then echo PRESENT:$p; fi; done"
              % " ".join(paths))
          return [p for p in paths if ("PRESENT:" + p) in out]

      machine.wait_for_unit("default.target")
      machine.succeed("install -d -m700 /run/user/0")

      # Create marker files/directories under the host's /dev for the device
      # paths the test expects to bind, plus one the sandbox never requests.
      machine.succeed("mkdir -p /dev/dri /dev/input /dev/bus/usb /dev/shm")
      machine.succeed("echo DRI-MARKER > /dev/dri/bwrapper-test")
      machine.succeed("echo INPUT-MARKER > /dev/input/bwrapper-test")
      machine.succeed("echo USB-MARKER > /dev/bus/usb/bwrapper-test")
      machine.succeed("echo SHM-MARKER > /dev/shm/bwrapper-test")
      machine.succeed("echo EXTRA-MARKER > /dev/bwrapper-test-extra")
      machine.succeed("echo UNREQUESTED-MARKER > /dev/bwrapper-test-unrequested")
      machine.succeed(
          "for f in /dev/uinput /dev/kvm; do "
          "test -e $f || echo MARKER > $f; done")

      # Default: only bubblewrap's basic device nodes are present.
      out = probe(
          "devices-default-probe",
          "test -c /dev/null && test -d /dev/shm && "
          "echo SHM-WRITE-OK > /dev/shm/inside && cat /dev/shm/inside")
      t.assertIn("SHM-WRITE-OK", out, "the default sandbox should have a writable private /dev/shm")
      assertAllPresent(
          "devices-default-probe",
          ["/dev/null", "/dev/zero", "/dev/full", "/dev/random", "/dev/urandom", "/dev/tty", "/dev/ptmx"])
      exposed = presentPaths("devices-default-probe", selected + [unrequested])
      t.assertEqual(exposed, [], "the default sandbox should not expose optional devices: %s" % exposed)

      # Individual device options bind exactly the requested paths.
      assertAllPresent("devices-selected-probe", selected)
      exposed = presentPaths("devices-selected-probe", [unrequested])
      t.assertEqual(exposed, [], "individual device options should not grant all of /dev: %s" % exposed)

      # devices.all binds the whole host /dev, restoring the previous behavior.
      assertAllPresent("devices-all-probe", selected + [unrequested])
      t.assertIn(
          "UNREQUESTED-MARKER", probe("devices-all-probe", "cat %s" % unrequested),
          "devices.all should expose unrequested host /dev entries")

      print("devices test passed")
    '';
}
