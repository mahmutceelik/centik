# Kullanım: perl run.pl <MediaBridge.dylib> <centik_stream|centik_send>
use strict; use DynaLoader;
my $h = DynaLoader::dl_load_file($ARGV[0], 0) or die DynaLoader::dl_error();
my $s = DynaLoader::dl_find_symbol($h, $ARGV[1]) or die "sembol yok: $ARGV[1]";
DynaLoader::dl_install_xsub("main::f", $s);
f();
