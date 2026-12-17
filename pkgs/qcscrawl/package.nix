{
  lib,
  buildGo127Module,
  fetchgit,
}:

buildGo127Module {
  pname = "qcscrawl";
  version = "0-unstable-2026-09-01";

  src = fetchgit {
    url = "https://tangled.org/ansxor.ca/qcscrawl";
    rev = "9f551fa7e638352874266208d80d67cbcb9e0c99";
    hash = "sha256-no7S5QTIybo+5vNf84waD7lCcQUhZ+fjXIa7sExJPgc=";
  };

  vendorHash = "sha256-ryA0qn1KKy7ngEfmrgW+NaXKL+Am2iA8s/9hLqP5H0s=";

  subPackages = [ "cmd/qcscrawl" ];

  meta = {
    description = "Read-only, local-first ContentAPI archive crawler for QCS";
    homepage = "https://tangled.org/ansxor.ca/qcscrawl";
    mainProgram = "qcscrawl";
    platforms = lib.platforms.linux;
  };
}
