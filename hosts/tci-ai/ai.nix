# The brain of TCI 2's townspeople: a language model on the RTX 5090 behind an
# OpenAI-compatible API (llama.cpp's llama-server).
#
#   http://10.10.10.17:8080/v1/chat/completions   what the game server calls
#   http://10.10.10.17:8080/                      a chat page, to try the model by hand
#   http://10.10.10.17:8080/health                {"status":"ok"} once the model is loaded
#
# The division of work: the game server asks "what does Rosa do next?" with a list of jobs
# to choose from, and does the walking and working itself. A request that carries a
# `response_format` with a JSON schema can only be answered in that shape, so the game
# never has to guess what a sentence means:
#
#   curl http://10.10.10.17:8080/v1/chat/completions -d '{
#     "messages": [
#       {"role": "system", "content": "You are Rosa, the baker. It is 6 AM and the flour is out."},
#       {"role": "user", "content": "What do you do next?"}],
#     "max_tokens": 120,
#     "response_format": {"type": "json_schema", "json_schema": {"name": "next", "schema": {
#       "type": "object",
#       "properties": {"job": {"enum": ["bake", "buy flour", "rest"]}, "says": {"type": "string"}},
#       "required": ["job", "says"]}}}}'
#
# No password: the firewall lets in the lab and studio networks and nobody else, and the
# model can only answer text. Don't forward the port on the router.
{
  config,
  lib,
  pkgs,
  cala-m-os,
  ...
}: let
  port = config.services.llama-cpp.settings.port;
  networks = [cala-m-os.ip.lab.subnet cala-m-os.ip.studio.subnet];
  rule = action: net: "iptables ${action} nixos-fw -p tcp -s ${net} --dport ${toString port} -j nixos-fw-accept";
in {
  # Build the CUDA kernels for the 5090 (Blackwell, compute capability 12.0) alone. This
  # isn't in the public cache: the first build downloads CUDA and compiles on the box.
  nixpkgs.config.cudaCapabilities = ["12.0"];

  services.llama-cpp = {
    enable = true;
    package = pkgs.llama-cpp.override {cudaSupport = true;};

    settings = {
      host = "0.0.0.0";
      port = 8080;

      # The model. To try another, change this line and rebuild: it is downloaded when the
      # service starts (this one 22 GB, once) and kept in /var/cache/llama-cpp.
      # This is a mixture of experts: 35B parameters of which 3B work on each word, which
      # is what makes many short decisions a minute cheap. Apache 2.0.
      hf-repo = "unsloth/Qwen3.6-35B-A3B-GGUF:UD-Q4_K_M";
      no-mmproj = true; # text only, no picture input
      alias = "npc"; # the name in the API, the same whatever model is behind it

      # Everything on the card; fail loudly rather than spill to the CPU.
      n-gpu-layers = "all";
      fit = "off";

      # Eight townspeople at a time, the rest wait in line. They share 64k tokens of
      # memory: a prompt can be long when the others are short.
      parallel = 8;
      kv-unified = true;
      ctx-size = 65536;

      # Answer straight away: thinking first costs seconds and most of the tokens.
      reasoning = "off";

      # The model's own advice for answers without thinking. A request can set others.
      temp = 0.7;
      top-p = 0.8;
      top-k = 20;

      metrics = true; # /metrics: requests waiting, tokens per second
    };
  };

  systemd.services.llama-cpp = {
    # The first start downloads the model.
    wants = ["network-online.target"];
    after = ["network-online.target" "nvidia-persistenced.service"];
    serviceConfig = {
      # The NVIDIA libraries read /proc/driver/nvidia, which "pid" hides.
      ProcSubset = lib.mkForce "all";
      RestartSec = lib.mkForce 15;
    };
  };

  networking.firewall.extraCommands = lib.concatMapStringsSep "\n" (rule "-A") networks;
  networking.firewall.extraStopCommands = lib.concatMapStringsSep "\n" (n: "${rule "-D" n} 2>/dev/null || true") networks;
}
