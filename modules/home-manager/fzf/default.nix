{
  config,
  pkgs,
  lib,
  self,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;
  fzf-rg = lib.getExe self.packages.${system}.fzf-ripgrep;
  fzf-k8s = lib.getExe self.packages.${system}.fzf-k8s;
  fzf-blame = lib.getExe self.packages.${system}.fzf-git-blame;

  fzf-preview =
    let
      src = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/junegunn/fzf/master/bin/fzf-preview.sh";
        hash = "sha256-DkoKSJtUfap13Y7u/WtShgZ3QBsrd1T938txoYZdRVI=";
        executable = true;
      };
    in
    pkgs.writeShellScriptBin "fzf-preview.sh" ''
      export PATH="${
        lib.makeBinPath [
          pkgs.bat
          pkgs.file
          pkgs.chafa
          pkgs.coreutils
        ]
      }:$PATH"
      export BAT_THEME="ansi"
      exec ${src} "$@"
    '';

  # Define FZF options here so they can be exported in shell init (avoids session var caching)
  fzfDefaultOpts = [
    "--height 100%"
    "--style full"
    "--layout default"
  ];
  fzfCtrlTCommand = "fd --type f --color=always";
  fzfAltCCommand = "fd --type d --color=always";
  fzfCtrlTOpts = [
    "--ansi"
    "--preview '${lib.getExe fzf-preview} {}'"
    "--bind 'focus:transform-preview-label:echo {}'"
    "--bind '?:toggle-preview'"
  ];
  fzfAltCOpts = [
    "--ansi"
    "--preview 'tree -C {}'"
    "--bind 'focus:transform-preview-label:echo {}'"
    "--bind '?:toggle-preview'"
  ];
  fzfCtrlROpts = [
    "--preview 'echo {}'"
    "--preview-window hidden"
    "--bind '?:toggle-preview'"
  ];

  toOpts = lib.concatStringsSep " ";

  # Pre-compute formatted option strings once; each is reused across three shell init blocks.
  defaultOptsStr = toOpts fzfDefaultOpts;
  ctrlTOptsStr = toOpts fzfCtrlTOpts;
  altCOptsStr = toOpts fzfAltCOpts;
  ctrlROptsStr = toOpts fzfCtrlROpts;
in
{
  programs.fzf = {
    enable = true;
    tmux.enableShellIntegration = config.programs.tmux.enable;
    defaultOptions = fzfDefaultOpts;
    fileWidget.command = fzfCtrlTCommand;
    fileWidget.options = fzfCtrlTOpts;
    changeDirWidget.command = fzfAltCCommand;
    changeDirWidget.options = fzfAltCOpts;
    historyWidget.options = fzfCtrlROpts;
  };

  programs.zsh.initContent = ''
    export LS_COLORS=""
    export FZF_DEFAULT_OPTS="${defaultOptsStr}"
    export FZF_CTRL_T_COMMAND="${fzfCtrlTCommand}"
    export FZF_CTRL_T_OPTS="${ctrlTOptsStr}"
    export FZF_ALT_C_COMMAND="${fzfAltCCommand}"
    export FZF_ALT_C_OPTS="${altCOptsStr}"
    export FZF_CTRL_R_OPTS="${ctrlROptsStr}"

    fzf-rg() { ${fzf-rg} "$BUFFER"; zle reset-prompt; }
    zle -N fzf-rg
    bindkey '^F' fzf-rg

    fzf-k8s() { ${fzf-k8s} "$BUFFER"; zle reset-prompt; }
    zle -N fzf-k8s
    bindkey '^K' fzf-k8s

    fzf-blame() { ${fzf-blame} "$BUFFER"; zle reset-prompt; }
    zle -N fzf-blame
    bindkey '^B' fzf-blame

    source ${pkgs.fzf-git-sh}/share/fzf-git-sh/fzf-git.sh

  '';

  programs.bash.initExtra = ''
    export LS_COLORS=""
    export FZF_DEFAULT_OPTS="${defaultOptsStr}"
    export FZF_CTRL_T_COMMAND="${fzfCtrlTCommand}"
    export FZF_CTRL_T_OPTS="${ctrlTOptsStr}"
    export FZF_ALT_C_COMMAND="${fzfAltCCommand}"
    export FZF_ALT_C_OPTS="${altCOptsStr}"
    export FZF_CTRL_R_OPTS="${ctrlROptsStr}"

    fzf-rg() { ${fzf-rg} "$READLINE_LINE"; }
    bind -x '"\C-f":fzf-rg'

    fzf-k8s() { ${fzf-k8s} "$READLINE_LINE"; }
    bind -x '"\C-k":fzf-k8s'

    fzf-blame() { ${fzf-blame} "$READLINE_LINE"; }
    bind -x '"\C-b":fzf-blame'

    source ${pkgs.fzf-git-sh}/share/fzf-git-sh/fzf-git.sh

  '';

  programs.fish.interactiveShellInit = ''
    set -gx LS_COLORS ""
    set -gx FZF_DEFAULT_OPTS "${defaultOptsStr}"
    set -gx FZF_CTRL_T_COMMAND "${fzfCtrlTCommand}"
    set -gx FZF_CTRL_T_OPTS "${ctrlTOptsStr}"
    set -gx FZF_ALT_C_COMMAND "${fzfAltCCommand}"
    set -gx FZF_ALT_C_OPTS "${altCOptsStr}"
    set -gx FZF_CTRL_R_OPTS "${ctrlROptsStr}"

    function fzf-rg; ${fzf-rg} (commandline); commandline -f repaint; end
    bind \cf fzf-rg

    function fzf-k8s; ${fzf-k8s} (commandline); commandline -f repaint; end
    bind \ck fzf-k8s

    function fzf-blame; ${fzf-blame} (commandline); commandline -f repaint; end
    bind \cb fzf-blame

    source ${pkgs.fzf-git-sh}/share/fzf-git-sh/fzf-git.fish

  '';

  home.packages = with pkgs; [
    fd
    ripgrep
    tree
  ];
}
