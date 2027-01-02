{
  lib,
  stdenv,
  buildGoModule,
  go_1_27,
  fetchFromTangled,
  installShellFiles,
  git,
  openssh,
}:

(buildGoModule.override { go = go_1_27; }) (finalAttrs: {
  pname = "tg";
  version = "0.14.0";

  src = fetchFromTangled {
    did = "did:plc:g5uweck3xar3m745g43giuhr";
    tag = "v${finalAttrs.version}";
    hash = "sha256-O4f8CkYTJ/mDYt/WKeFqS8Yzi6qmGijWc88XWIt7AFw=";
  };

  # Upstream asks for the newest Go patch release; nixpkgs trails it. Drop this
  # once go_1_27 >= 1.27.4.
  postPatch = ''
    substituteInPlace go.mod --replace-fail "go 1.27.4" "go 1.27.0"
  '';

  proxyVendor = true;
  vendorHash = "sha256-J6cQXYq2vsbjd1yrlFV4bdW6aEE9henQCnOWSD4pcH4=";
  subPackages = [ "cmd/tg" ];

  nativeBuildInputs = [ installShellFiles ];
  nativeCheckInputs = [
    git
    openssh
  ];

  postInstall = lib.optionalString (stdenv.buildPlatform.canExecute stdenv.hostPlatform) ''
    manPageDir=$(mktemp -d)
    $out/bin/tg man "$manPageDir"
    installManPage "$manPageDir"/*
    installShellCompletion --cmd tg \
      --bash <($out/bin/tg completion bash) \
      --fish <($out/bin/tg completion fish) \
      --zsh <($out/bin/tg completion zsh)
  '';

  meta = {
    description = "Terminal client for Tangled";
    homepage = "https://tangled.org/aly.gg/tg";
    license = lib.licenses.gpl3Plus;
    mainProgram = "tg";
    platforms = lib.platforms.unix;
  };
})
