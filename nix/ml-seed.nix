# The first compiler runs under kaem, before a POSIX shell or stdenv exists.
{ lib, minimal, fetchurl, kaem, stage0-posix, mes-libc }:
let
  m2libc = stage0-posix.m2libc;
  run = name: kaem.runCommand name { M2LIBC_PATH = m2libc; };
  m2 = input: output: ''
    M2-Mesoplanet --operating-system Linux --architecture amd64 -f ${input} -o ${output}
    chmod 555 ${output}
  '';
  stages = ../ccc/stages;
  cc = ../ccc/cc;
  frontend = parts: driver: name:
    let files = lib.filter (s: s != "") (lib.splitString "\n" (builtins.readFile (cc + "/PARTS-${parts}")));
    in ''
      catm ${name}.ml ${lib.concatMapStringsSep " " (part: "${cc}/${part}") files} ${cc}/dev/${driver}main.ml
      ./mzvm mltc ${name}.ml
      ./mzvm fast ${name}.ml ${name}.s --uncurry
      ./mzvm asm-fast ${name}.s ''${out}/${name}
    '';
  ccc = run "ml-bootstrap-ccc" ''
    mkdir ''${out}
    ${m2 ../ccc/vm/mzvm.c "mzvm"}
    ${m2 ../ccc/seed/mlc-interp-seed.c "seed"}
    ${m2 ./compare.c "compare"}
    ${m2 "${../hcc/cbits}/hcc_m1.c" "backend"}
    ./seed ${stages}/data-lambda.ml ${stages}/data-lambda.ml lambda
    ./mzvm lambda ${stages}/data-lambda.ml self
    ./compare lambda self
    ./mzvm lambda ${stages}/adt-compiler.ml adt
    ./mzvm adt ${stages}/parenthetical.ml asm.s
    ./seed ${stages}/parenthetical.ml asm.s asm
    ./mzvm adt ${stages}/adt-compiler.ml self.s
    ./mzvm asm self.s self
    ./compare adt self
    ./mzvm adt ${stages}/pattern-compiler.ml pattern.s
    ./mzvm asm pattern.s pattern
    ./mzvm pattern ${stages}/pattern-compiler.ml self.s
    ./mzvm asm self.s self
    ./compare pattern self
    ./mzvm pattern ${stages}/pattern-compiler.ml fast.s --uncurry
    ./mzvm asm fast.s fast
    ./mzvm fast ${stages}/pattern-compiler.ml self.s --uncurry
    ./compare fast.s self.s
    ./mzvm fast ${stages}/parenthetical.ml asm-fast.s --uncurry
    ./mzvm asm asm-fast.s asm-fast
    ./mzvm fast ${../ccc/mlc/mltc.ml} mltc.s --uncurry
    ./mzvm asm-fast mltc.s mltc
    ./mzvm mltc ${../ccc/mlc/mltc.ml}
    ${lib.concatMapStringsSep "\n" (file: "./mzvm mltc ${stages}/${file}")
      (lib.filter (lib.hasSuffix ".ml") (builtins.attrNames (builtins.readDir stages)))}
    ${frontend "cc1" "cc1" "cc1"}
    ${frontend "ccpp" "cpp" "cpp"}
    cp mzvm ''${out}/mzvm
    cp backend ''${out}/backend
    chmod 555 ''${out}/mzvm
    chmod 555 ''${out}/backend
  '';
  rev = (import ./source-pins.nix).JANNEKE_TINYCC_REV;
  archive = fetchurl {
    url = "https://repo.or.cz/tinycc.git/snapshot/${rev}.tar.gz";
    hash = "sha256-MRuqq3TKcfIahtUWdhAcYhqDiGPkAjS8UTMsDE+/jGU=";
  };
  source = run "ml-tinycc-source" ''
    ungz --file ${archive} --output tinycc.tar
    mkdir ''${out}
    cd ''${out}
    untar --file ''${NIX_BUILD_TOP}/tinycc.tar
    cd tinycc-${builtins.substring 0 7 rev}
    replace --file libtcc.c --output libtcc.c --match-on "s->ms_extensions = 1;" --replace-with "s->ms_extensions = 1; s->static_link = 1;"
    replace --file i386-asm.c --output i386-asm.c --match-on "switch(size)" --replace-with "if (reg >= 8) { cstr_printf(add_str, \"%%r%d%c\", reg, (size == 1) ? 'b' : ((size == 2) ? 'w' : ((size == 4) ? 'd' : ' '))); return; } switch(size)"
    replace --file tccgen.c --output tccgen.c --match-on "vpush_type_size(pointed_type(&vtop[-1].type), &align);" --replace-with "vpush_type_size(pointed_type(&vtop[-1].type), &align); if (!(vtop[-1].type.t & VT_UNSIGNED)) gen_cast_s(VT_PTRDIFF_T);"
  '';
  src = "${source}/tinycc-${builtins.substring 0 7 rev}";
  support = ../hcc/support;
  config = builtins.toFile "config.h" ''
    #define BOOTSTRAP 1
    #define HAVE_LONG_LONG 1
    #define HAVE_SETJMP 1
    #define HAVE_BITFIELD 1
    #define HAVE_FLOAT 1
    #define TCC_TARGET_X86_64 1
    #define inline
    #define CONFIG_TCCDIR ""
    #define CONFIG_SYSROOT ""
    #define CONFIG_TCC_CRTPREFIX "{B}"
    #define CONFIG_TCC_ELFINTERP "/mes/loader"
    #define CONFIG_TCC_LIBPATHS "{B}"
    #define TCC_LIBGCC "libc.a"
    #define TCC_LIBTCC1 "libtcc1.a"
    #define CONFIG_TCC_LIBTCC1_MES 0
    #define CONFIG_TCCBOOT 1
    #define CONFIG_TCC_STATIC 1
    #define CONFIG_USE_LIBGCC 1
    #define TCC_MES_LIBC 1
    #define TCC_VERSION "0.9.28"
    #define ONE_SOURCE 1
    #define CONFIG_TCC_SEMLOCK 0
  '';
  headers = "${src}/include:${mes-libc}/include";
  flags = "-I . -I ${src}/include -I ${mes-libc}/include -D__linux__=1";
  compile = file: name: ''
    ${ccc}/mzvm ${ccc}/cpp ${flags} -o ${name}.i ${file}
    ${ccc}/mzvm ${ccc}/cc1 --from-hcpp --target amd64 --m1-ir -o ${name}.ir ${name}.i
    ${ccc}/backend --target amd64 ${name}.ir ${name}.M1
  '';
  seed = run "ml-tinycc-stage1" ''
    cp ${config} config.h
    ${compile "${support}/tcc-bootstrap-support.c" "support"}
    ${compile "${support}/tcc-final-overrides.c" "overrides"}
    ${compile "${src}/tcc.c" "tcc"}
    M1 --architecture amd64 --little-endian -f ${m2libc}/amd64/amd64_defs.M1 -f ${support}/amd64-compat.M1 -f ${support}/amd64-start.M1 -f ${support}/amd64-memory.M1 -f support.M1 -f tcc.M1 -f overrides.M1 -f ${support}/amd64-syscalls.M1 --output tcc.hex2
    hex2 --architecture amd64 --little-endian --base-address 0x00600000 --file ${m2libc}/amd64/ELF-amd64.hex2 --file tcc.hex2 --file ${builtins.toFile "end.hex2" ":ELF_end\n"} --output ''${out}
    chmod 555 ''${out}
    ''${out} -dumpversion
  '';
  compiler = kaem.runCommand "ml-tinycc-bootstrappable" {
    passthru.tests.get-version = result: run "ml-tinycc-version" ''
      ${result}/bin/tcc -dumpversion
      mkdir ''${out}
    '';
  } ''
    cp ${config} config.h
    ${lib.concatMapStringsSep "\n" (name: "${seed} -c -std=c11 ${flags} -o ${name}.o ${mes-libc}/lib/${name}.c") [ "crt1" "crti" "crtn" "libc" ]}
    ${seed} -c ${flags} -DTCC_TARGET_X86_64=1 -o libtcc1.o ${src}/lib/libtcc1.c
    mkdir -p ''${out}/bin
    ${seed} -nostdlib crt1.o crti.o ${flags} -DCONFIG_TCC_SYSINCLUDEPATHS=\"${headers}\" ${src}/tcc.c libc.o libtcc1.o crtn.o -o ''${out}/bin/tcc
    ''${out}/bin/tcc -dumpversion
  '';
  common = import (minimal + "/tinycc/common.nix") { inherit lib kaem mes-libc; buildPlatform.system = "x86_64-linux"; };
in {
  # nixpkgs normally builds this symlink helper with MesCC.
  ln-boot = run "ml-ln-boot" ''
    mkdir -p ''${out}/bin
    ${m2 (minimal + "/ln-boot/ln.c") "ln"}
    cp ln ''${out}/bin/ln
    chmod 555 ''${out}/bin/ln
  '';
  tinycc-bootstrappable = lib.recurseIntoAttrs {
    inherit compiler;
    libs = common.recompileLibc {
      pname = "ml-tinycc";
      version = "0.9.28";
      inherit src;
      tcc = compiler;
      libtccOptions = "-DTCC_TARGET_X86_64=1";
      libtccSources = [ "${src}/lib/libtcc1.c" "${src}/lib/alloca.S" ];
      libtccObjects = [ "libtcc1.o" "alloca.o" ];
    };
  };
}
