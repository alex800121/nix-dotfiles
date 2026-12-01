{ lib, ... }: {
  services.logind.settings.Login = {
    HandleLidSwitch = lib.mkDefault "suspend";
    HandleLidSwitchDocked = lib.mkDefault "ignore";
    HandleLidSwitchExternalPower = lib.mkDefault "suspend";
    KillUserProcesses = lib.mkDefault false;
    HandlePowerKey = lib.mkDefault "suspend";
    HandlePowerKeyLongPress = lib.mkDefault "poweroff";
    SleepOperation = lib.mkDefault "suspend-then-hibernate suspend hibernate";
  };

  systemd.sleep.settings.Sleep = {
    HibernateDelaySec = lib.mkDefault "15min";
    HibernateOnACPower = lib.mkDefault "no";
    AllowSuspend = lib.mkDefault true;
    AllowHibernation = lib.mkDefault true;
    AllowSuspendThenHibernate = lib.mkDefault true;
  };
  # services.fprintd.enable = true;
  # services.fprintd.tod.enable = true;
  # services.fprintd.tod.driver = pkgs.libfprint-2-tod1-goodix;
}
