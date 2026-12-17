{ ... }:

{
  # Qwen4-35B-A3B (Compact) on Strata's HIP engine, OpenAI-compatible API and
  # chat page on http://127.0.0.1:8080. Strata is not in nixpkgs: its Terminal
  # lives in ~/.local/share/strata (install.sh, updated with `strata update`).
  # The run config was written by
  #   strata launch --family qwen4-35b-a3b --model compact --context 64k \
  #     --vision off --thinking off --set vram-reserve=3072 --set idle-unload=300
  # then given "lazy_load": true, "port": 8080 and "cors_origins": ["*"] (web
  # pages such as the sbs2 summary script call it cross-origin; without it the
  # browser's CORS preflight fails). Its 3 GiB VRAM reserve keeps
  # 80% of the experts on the card (rest pinned in RAM) and leaves room for the
  # desktop. The model loads on the first request and unloads after 5 idle
  # minutes, so games get the card back.
  systemd.user.services.strata = {
    description = "Strata local LLM server (Qwen4-35B-A3B)";
    wantedBy = [ "default.target" ];
    unitConfig = {
      ConditionPathExists = [
        "%h/.local/bin/strata"
        "%h/.local/state/strata/launch/compact-64k.json"
      ];
    };
    serviceConfig = {
      ExecStart = "%h/.local/bin/strata serve --profile %h/.local/state/strata/launch/compact-64k.json --port 8080";
      Restart = "on-failure";
      RestartSec = 5;
    };
  };
}
