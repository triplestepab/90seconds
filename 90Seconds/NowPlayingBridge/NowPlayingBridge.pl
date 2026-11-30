use strict;
use warnings;
use DynaLoader;

my $library = shift @ARGV or die "Missing Now Playing library\n";
my $handle = DynaLoader::dl_load_file($library, 0) or die DynaLoader::dl_error();
my $symbol = DynaLoader::dl_find_symbol($handle, "ninety_now_playing_stream") or die DynaLoader::dl_error();
DynaLoader::dl_install_xsub("main::stream", $symbol);
stream();
