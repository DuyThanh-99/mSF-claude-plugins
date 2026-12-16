#!/usr/bin/perl
# Reads a shell command on stdin and prints what it would write to, for hooks/guard-shared-org.sh. It runs
# nothing. One fact per line, fields split by \x1f:
#   T value label   a Salesforce org a write goes to (alias or username; may still hold a $variable)
#   M given         a write through mlocal; given = ORG_ALIAS set for the run ("" when none)
#   O               a write to the org in the local_org option (sf-demo without --org)
#   L alias         a login that points this alias at another org
#   S               a write to the shared staging backend
#   A reason        ask, whatever the org
# Env: GUARD_CWD = folder the command starts in; GUARD_ORGS = aliases and usernames sf knows, one per line.
#
# It parses first (quotes, $(...), subshells, heredocs, pipes), then walks the commands in order while keeping
# track of the folder and the variables. Text is only a command where something runs it: the arguments of
# programs in %DATA and heredocs written to documents are not. A program it doesn't know counts as one that
# may run its arguments. Only core Perl, so macOS /usr/bin/perl is enough. Cases: tests/guards.sh.
use strict; use warnings; no warnings 'recursion';

# ---- sf commands -------------------------------------------------------------------------------------
# From the oclif manifests of sf 2.159. sf accepts the words of a command in any order, so they are compared
# sorted. The longest known command at the start wins: "package version create list" only reads.
my %KIND;
sub sf_table { my ($kind, $text) = @_; for (split /[,\n]/, $text) { my @w = split ' '; $KIND{join ' ', sort @w} = $kind if @w } }
sf_table(write => 'project deploy start, project deploy validate, project deploy quick, project deploy resume, project deploy cancel
  deploy metadata, deploy metadata validate, deploy metadata quick, deploy metadata resume, deploy metadata cancel
  source deploy, source push, source delete, mdapi deploy, project delete source
  data create record, data create file, data update record, data update bulk, data update resume, data upsert bulk, data upsert resume
  data delete record, data delete bulk, data delete resume, data import tree, data import bulk, data import resume, data resume
  apex run, apex execute, apex run test, apex trace create, apex trace delete, logic run test, flow run test
  agent activate, agent deactivate, agent create, agent publish authoring-bundle, agent test create, agent test run, agent test resume, agent test run-eval
  agent adl create, agent adl delete, agent adl update, agent adl upload, agent adl file add, agent adl file delete
  agent mcp create, agent mcp delete, agent mcp update, agent mcp asset replace
  org assign permset, org assign permsetlicense, user permset assign, user permsetlicense assign
  org create user, user create, org create agent-user, org generate password, user password generate
  org create sandbox, env create sandbox, org delete sandbox, env delete sandbox, org refresh sandbox, org resume sandbox, env resume sandbox
  org delete scratch, env delete scratch, org delete, org create shape, org delete shape, sandbox clone, org clone
  community create, community publish
  package install, package uninstall, package bundle install, package bundle uninstall, package1 version create');
sf_table(hub => 'package version create, package version promote, package version update, package version delete, package create, package update
  package delete, package convert, package push-upgrade schedule, package push-upgrade abort, package bundle create, package bundle delete
  package bundle version create, org create snapshot, org delete snapshot');
sf_table(pipeline => 'project deploy pipeline start, project deploy pipeline validate, project deploy pipeline quick, project deploy pipeline resume');
sf_table(tail => 'apex tail log');
sf_table(api => 'api request rest, api request graphql');
sf_table(config => 'config set'); sf_table(unset => 'config unset'); sf_table(alias => 'alias set');
sf_table(login => 'org login web, org login jwt, org login sfdx-url, org login access-token, auth web login, auth jwt grant, auth sfdxurl store
  auth accesstoken store, auth device login');
# These hold a word of the fallback below but change nothing in an org, or only create a new scratch org.
sf_table(read => 'project deploy report, project deploy preview, project deploy pipeline report, deploy metadata report, deploy metadata preview
  project delete tracking, project reset tracking, source tracking clear, source tracking reset, org create scratch, env create scratch, org resume scratch
  env resume scratch, org enable tracking, org disable tracking, package install report, package uninstall report, package version create list, package version create report
  package1 version create get, package bundle install report, package bundle version create list, package bundle version create report
  agent trace delete, project create, source manifest create, cmdt create, cmdt field create, cmdt record create, cmdt record insert
  apex class create, apex trigger create, lightning app create, lightning component create, lightning event create, lightning interface create
  lightning test create, lightning lwc test create, lightning lwc test run, lightning lwc test setup, staticresource create, visualforce page create, visualforce component create
  analytics template create, autocomplete create, picklist create, skinnyprofile create, plugins install, plugins update, plugins add
  scanner rule add, scanner rule remove, data bulk status, data bulk results, code-analyzer run, scanner run, scanner run dfa, data plan generate');
my $BOOLEAN = qr/^--(?:json|async|concise|verbose|dry-run|ignore-(?:conflicts|errors|warnings)|no-prompt|purge-on-delete|synchronous|code-coverage|detailed-coverage|use-tooling-api|skip-validation|force)$/;
# A command that isn't in any list (a plugin, a newer sf) is a write when it has one of these words.
my %VERB = map { $_ => 1 } qw(deploy push create update upsert delete import insert install uninstall publish activate deactivate assign add set
  replace upload enable suspend resume empty fix restrict unrestrict recalculate run execute promote clone refresh);

my %DATA = map { $_ => 1 } qw(cat head tail less more bat grep egrep fgrep rg ag ls wc diff stat file chmod chown cp mv rm mkdir touch ln tee nl cut sort uniq tr
  sed awk gawk jq yq gh git echo printf find fd tree code cursor open which type man test shellcheck shfmt basename dirname realpath readlink pbcopy
  read case true false sleep cmp comm column date du df prettier eslint jest pytest ruff black mypy exit return break continue wait kill set
  unset hash complete shopt), '[', '[[', ':';
my %SHELL = map { $_ => 1 } qw(bash sh zsh dash ksh);
my $SHELL_OPT = qr/^(?:[-+]\w*[oO]|--(?:rcfile|init-file))$/;   # the next word is its value: -o pipefail, -euo pipefail
my %INTERP = map { $_ => 1 } qw(node nodejs tsx ts-node deno bun ruby perl osascript);
my %WRAP = map { $_ => 1 } qw(env sudo doas nohup command builtin exec time caffeinate stdbuf nice timeout gtimeout watch xargs gxargs parallel npx pnpx bunx yarn pnpm npm arch setsid script unbuffer screen tmux);
my $RUNNABLE = qr/^(?:sf(?:dx)?|\@salesforce\/cli(?:\@.*)?|sf-demo|mlocal|g?make|cd|pushd|eval|source|\.|git|(?:ba|z|da|k)?sh|python[\d.]*|node|tsx|ts-node)$/;
my $SCRIPT = qr/\.(?:bash|sh|zsh|py|mjs|cjs|js|mts|ts)$/;
my $STEM = qr/(?:scripts|steps)\/[^"'\s]*\.(?:bash|sh|py|mjs)|sync_local_data\.bash|update_sf_\w+\.py/;
my $STAGING_SCRIPT = qr/(?:^|\/)(?:sync_local_data\.(?:bash|sh)|update_sf_[\w*?]*_id_to_bo\.py)$/;

my $cmd = do { local $/; <STDIN> } // '';
my %known = map { $_ => 1 } grep { length } split /\n/, $ENV{GUARD_ORGS} // '';
alarm($ENV{GUARD_TIMEOUT} || 6); $SIG{ALRM} = sub { print STDERR "too slow\n"; exit 3 };

my %said;
sub fact { my $l = join "\x1f", map { s/[\x1f\n]/ /gr } @_; print "$l\n" unless $said{$l}++ }
sub ask_for { fact('A', $_[0]) }

# ---- parser: text -> list of nodes {op, words, subs, group, heredocs, files, arrays} -----------------
# op is what stands before the command: '' ; && || |. subs are the $(...) and <(...) in it, group is (...).
our ($s, $plain_dq, @pending);   # pos($s) is the cursor
sub parse {
  my ($text) = @_;
  local ($s, $plain_dq, @pending) = ($text, 0);
  my $r = eval { pos($s) = 0; list('') };
  # An unclosed " runs to the end of the text. The shell would reject it, so read it again with " as a plain character.
  if (!$r) { die $@ if $@ ne "unclosed\n"; $plain_dq = 1; @pending = (); pos($s) = 0; $r = list('') }
  return $r;
}
sub new_node { return { op => $_[0], words => [], subs => [], heredocs => [], files => [], arrays => {} } }
sub list {   # up to $end: ')' '`' or '' for the end of the text
  my ($end) = @_;
  my (@out, $w); my $n = new_node(';'); my $next_is_file = 0;
  my $word = sub {
    return unless defined $w;
    if ($next_is_file) { push @{$n->{files}}, $w if $next_is_file == 1; push @{$n->{heredocs}}, { body => $w, raw => 1 } if $next_is_file == 2; $next_is_file = 0 }
    else { push @{$n->{words}}, $w }
    undef $w;
  };
  my $close = sub {   # the node ends; $_[0] = operator in front of the next one
    $word->();
    push @out, $n if @{$n->{words}} || @{$n->{subs}} || $n->{group} || @{$n->{files}} || @{$n->{heredocs}} || %{$n->{arrays}};
    $n = new_node($_[0]); $next_is_file = 0;
  };
  while (1) {
    if ($s =~ /\G[ \t\r]+/gc) { $word->(); next }
    if ($s =~ /\G([^\s\\'"`\$#;|&()<>]+)/gc) { $w = ($w // '') . $1; next }
    if ((pos($s) // 0) >= length $s) { $close->(';'); return \@out }   # not \G\z: it matches only once at a position
    if ($s =~ /\G\\\r?\n/gc) { $word->(); next }
    if ($s =~ /\G\\(.)/gcs) { $w = ($w // '') . $1; next }
    if ($s =~ /\G\\/gc) { next }
    if ($s =~ /\G\n/gc) { $close->(';'); heredoc_bodies($end); next }
    if ($s =~ /\G#/gc) { if (defined $w) { $w .= '#' } else { $s =~ /\G[^\n]*/gc } next }
    if ($s =~ /\G'/gc) {
      my $e = index $s, "'", pos $s;
      if ($e < 0) { $w = ($w // '') . "'"; next }
      $w = ($w // '') . substr($s, pos $s, $e - pos $s); pos($s) = $e + 1; next;
    }
    if ($s =~ /\G\$'((?:[^'\\]++|\\.)*+)'/gcs) { my $t = $1; $t =~ s/\\(.)/$1 eq 'n' ? "\n" : $1 eq 't' ? "\t" : $1/ges; $w = ($w // '') . $t; next }
    if ($s =~ /\G"/gc) { $w = ($w // '') . ($plain_dq ? '"' : quoted($n->{subs}, '"')); next }
    if ($s =~ /\G`/gc) { if ($end eq '`') { $close->(';'); return \@out } $w = ($w // '') . substitution($n->{subs}, '`'); next }
    if (arithmetic($n->{subs}, '$((')) { $w = ($w // '') . '$((...))'; next }
    if ($s =~ /\G\$\(/gc) { $w = ($w // '') . substitution($n->{subs}, ')'); next }
    if ($s =~ /\G(\$\{[^}]*\}|\$)/gc) { $w = ($w // '') . $1; next }
    if ($s =~ /\G[<>]\(/gc) { $word->(); push @{$n->{subs}}, list(')'); push @{$n->{words}}, '<(...)'; next }
    if ($s =~ /\G<<<[ \t]*/gc) { $word->(); $next_is_file = 2; next }
    if ($s =~ /\G<<(-?)[ \t]*(?:'([^'\n]+)'|"([^"\n]+)"|\\?([^\s;|&()<>'"]+))/gc) {
      my ($strip, $delim, $literal) = ($1, $2 // $3 // $4, defined $2 || defined $3 || substr($&, -length($4 // '') - 1, 1) eq '\\');
      $word->(); my $h = { body => '', subs => [] }; push @{$n->{heredocs}}, $h; push @pending, [$h, $delim, $strip, $literal]; next;
    }
    if ($s =~ /\G(?:&>>?|>&|<&|<>|>>|>\||<|>)/gc) {
      my $op = $&;
      undef $w if defined $w && $w =~ /^\d+$/;   # 2> is a file descriptor
      $word->(); next if $op =~ /&$/ && $s =~ /\G[\d-]+/gc;
      $next_is_file = $op =~ /^<&?$/ ? 3 : 1; next;   # 3: a file that is read, not kept
    }
    if ($s =~ /\G(&&|\|\||\|&|\||;;&?|;&?|&)/gc) { $close->($1 eq '&&' || $1 eq '||' ? $1 : $1 =~ /^\|/ ? '|' : ';'); next }
    if (!defined $w && arithmetic($n->{subs}, '((')) { next }
    if ($s =~ /\G\(/gc) {
      if (defined $w && $w =~ /^(\w+)\+?=$/) { my $name = $1; undef $w; push @{$n->{arrays}{$name}}, map { @{$_->{words}} } @{list(')')}; next }   # name=(...)
      if (defined $w && $s =~ /\G[ \t]*\)/gc) { undef $w; next }   # name() starts a function
      $word->(); my $g = list(')');
      if ($n->{group}) { push @{$n->{group}}, @$g } else { $n->{group} = $g }
      next;
    }
    if ($s =~ /\G\)/gc) { $close->(';'); return \@out if $end eq ')'; next }   # without an open one: a case pattern
    $s =~ /\G./gcs;
  }
}
sub substitution {   # after $( or `: keeps the commands in @$subs and returns the text that stands for the result
  my ($subs, $end) = @_;
  my $in = list($end); push @$subs, $in;
  if (@$in == 1) {
    my @w = @{$in->[0]{words}};
    return $w[-1] if @w && ($w[0] eq 'which' || "@w[0 .. ($#w > 0 ? 1 : 0)]" eq 'command -v');
    return '$(' . join(' ', @w) . ')' if length("@w") < 60;
  }
  return '$(...)';
}
sub arithmetic {   # skips $((...)) or ((...)), where << is no heredoc; a $(...) in it still runs
  my ($subs, $open) = @_; my $from = pos($s) // 0;
  return 0 unless substr($s, $from, length $open) eq $open;
  my $at = $from + length $open; my $depth = 2; pos($s) = $at;
  while ($s =~ /\G[^()]*([()])/gc) {
    if ($1 eq '(') { last if ++$depth > 20 } else { $depth-- }
    last if pos($s) - $from > 1000 || $depth == 0;
    next unless $depth == 1;
    last unless substr($s, pos $s, 1) eq ')';   # $((a); (b)): subshells
    my $end = pos($s) + 1; my $text = substr $s, $at, $end - 2 - $at;
    if ($text =~ /\$\(|`/) { local ($s, $plain_dq, @pending) = ($text, 1); pos($s) = 0; quoted($subs, '') }
    pos($s) = $end; return 1;
  }
  pos($s) = $from; return 0;
}
sub quoted {   # inside "...": up to $end, or to the end of the text when $end is ''
  my ($subs, $end) = @_; my $t = '';
  while (1) {
    if ($s =~ /\G([^"\\`\$]+)/gc) { $t .= $1; next }
    if ($s =~ /\G"/gc) { return $t if $end eq '"'; $t .= '"'; next }
    if ($s =~ /\G\\\n/gc) { next }
    if ($s =~ /\G\\([\\"`\$])/gc) { $t .= $1; next }
    if (arithmetic($subs, '$((')) { $t .= '$((...))'; next }
    if ($s =~ /\G\$\(/gc) { $t .= substitution($subs, ')'); next }
    if ($s =~ /\G`/gc) { $t .= substitution($subs, '`'); next }
    if ((pos($s) // 0) >= length $s) { return $t if $end eq ''; die "unclosed\n" }
    $s =~ /\G(.)/gcs; $t .= $1;
  }
}
sub heredoc_bodies {
  my ($end) = @_;
  while (my $p = shift @pending) {
    my ($h, $delim, $strip, $literal) = @$p; my @lines;
    while ($s =~ /\G([^\n]*)(\n|\z)/gc) {
      my ($l, $nl) = ($1, $2); (my $t = $l) =~ s/^\t+// if $strip; $t = $l unless $strip;
      last if $t =~ /^\Q$delim\E\r?$/;
      if ($end eq ')' && $t =~ /^\Q$delim\E\)/) { pos($s) -= length($t) + length($nl) - length($delim); last }   # bash ends it there too
      push @lines, $l; last if $nl eq '';
    }
    $h->{body} = join "\n", @lines;
    next if $literal || $h->{body} !~ /\$\(|`/;
    local ($s, $plain_dq, @pending) = ($h->{body}, 1);   # without quotes around the word, $(...) in the body runs
    pos($s) = 0; quoted($h->{subs}, '');
  }
}

# ---- walk --------------------------------------------------------------------------------------------
my $start = $ENV{GUARD_CWD} || '.';
my %var;         # name -> [words] assigned once, unconditionally; undef when that isn't certain
my %loop;        # name -> [words] of a for loop
my %was;         # name -> every value assigned to it, for a variable that is run as a command
my @org_assign;  # ORG=x and the like, anywhere: they count for every write in the command
my $wrote = 0; my $depth = 0;
my $MAX_DIRS = 12;

sub child { my ($c) = @_; return { dirs => [@{$c->{dirs}}], seen => [@{$c->{seen}}], stack => [], env => {%{$c->{env}}}, nocd => $c->{nocd} } }
sub run_code {   # text that a shell will run, in its own process
  my ($text, $c, %o) = @_;
  if ($text =~ /^\s*\$\{?(\w+)\}?\s*$/ && (my $v = $var{$1} || $loop{$1})) { run_code($_, $c, %o) for grep { !/^\s*\$/ } @$v; return }
  if (++$depth > 12) { ask_for('this command nests too deeply to be checked. Confirm that it does not write to a shared org.') }
  else { my $in = child($c); $in->{nocd} = 1 if $o{nocd}; walk(parse($text), $in) }
  $depth--;
}
# Python, JavaScript... Commands sit in strings ("sf ... -o x") and in lists ("sf", "data", ...), often over several
# lines and with values put in between. So: text -> tokens -> for each command the words up to the end of its call.
# A value that can't be known becomes a $name, which the rest treats like a shell variable.
sub tokens {   # [type, text]: s string, i name, ( ) brackets, ',' '+' '\n' and '.' for anything else; and the text outside strings
  my ($t) = @_; my @k; my $bare = '';
  pos($t) = 0;
  while (pos($t) < length $t) {
    if ($t =~ /\G[ \t\r]+/gc) { $bare .= ' '; next }
    if ($t =~ /\G[frbuFRBU]{0,2}("""|\'\'\')(.*?)(?:\1|\z)/gcs) { push @k, ['s', unescape($2)]; $bare .= "\n"; next }
    if ($t =~ /\G[frbuFRBU]{0,2}"((?:[^"\\\n]++|\\.)*+)"/gcs || $t =~ /\G[frbuFRBU]{0,2}'((?:[^'\\\n]++|\\.)*+)'/gcs || $t =~ /\G`((?:[^`\\]++|\\.)*+)`/gcs) {
      push @k, ['s', unescape($1)]; $bare .= "\n"; next;
    }
    if ($t =~ /\G(?<![^\s;{}])(?:#|\/\/)[^\n]*/gc || $t =~ /\G\/\*.*?\*\//gcs) { next }
    if ($t =~ /\G([A-Za-z_\$][\w\$]*)/gc) { push @k, ['i', $1]; $bare .= $1; next }
    $t =~ /\G(.)/gcs; my $x = $1; $bare .= $x =~ /[()\[\]{};]/ ? "\n" : $x;
    push @k, [$x =~ /[(\[{]/ ? '(' : $x =~ /[)\]}]/ ? ')' : $x =~ /[,+\n]/ ? $x : '.', $x];
  }
  return (\@k, $bare);
}
sub unescape { my ($t) = @_; $t =~ s/\\(\r?\n|.)/$1 eq 'n' ? "\n" : $1 eq 't' ? "\t" : $1 =~ m{\n} ? ' ' : $1 eq '\\' ? '\\' : $1/ges if index($t, '\\') >= 0; return $t }
my $TOOL = qr/(?:[^\s"']*\/)?(?:mlocal|g?make|(?:ba|z)?sh)/;
sub run_program_text {
  my ($text, $c) = @_;
  return unless $text =~ /\bsf(?:dx)?\b|mlocal|make|sh\b|$STEM/;
  my ($k, $bare) = tokens($text); my (%val, @at);
  my $fill = sub {   # {name} and ${name} in a string
    my ($t) = @_; return $t if index($t, '{') < 0;
    for (1 .. 4) { last unless $t =~ s/\$?\{([^{}]*)\}/defined $val{$1} ? $val{$1} : '$' . ($1 =~ m{(\w+)} ? $1 : '_')/ge }
    return $t;
  };
  my $value = sub { my ($x) = @_; return $x->[0] eq 's' ? $fill->($x->[1]) : defined $val{$x->[1]} ? $val{$x->[1]} : undef };
  my $skip = sub {   # from an opening bracket to behind its closing one
    my ($i) = @_; my $d = 0;
    for (; $i < @$k; $i++) { $d++ if $k->[$i][0] eq '('; $d-- if $k->[$i][0] eq ')'; return $i + 1 if $d <= 0 }
    return $i;
  };
  my $next = sub { my ($i) = @_; $i++ while $i < @$k && $k->[$i][0] eq "\n"; return $i };
  # One value from token $i: strings and names joined by + or standing side by side. Returns (text, where it ends).
  my $join = sub {
    my ($i, $one_line) = @_; my $t = '';
    while ($i < @$k) {
      my $x = $k->[$i];
      if ($x->[0] eq 's') { $t .= $value->($x); $i++ }
      elsif ($x->[0] eq 'i') { my $v = $value->($x); $t .= $v // "\$$x->[1]"; $i++ }
      elsif ($x->[0] eq '(') { my $e = $skip->($i); $t .= '$_' if $t eq ''; $i = $e; }   # a call, an index or (...) around something
      elsif ($x->[0] eq '.' && $x->[1] eq '.') { $i++; $t =~ s/^\$[\w.]*\z/\$_/; $i++ if $i < @$k && $k->[$i][0] eq 'i' }   # x.y
      elsif ($x->[0] eq '+') { $i++ }
      elsif ($x->[0] eq "\n") { my $j = $next->($i); last if $j >= @$k || $one_line && $k->[$j][0] !~ /^[s+]$/; $i = $j }
      elsif ($x->[0] =~ /^[,)]$/ || $x->[1] eq ';') { last }
      else { $i++ }
    }
    return ($t, $i);
  };
  my $list = sub {   # the words of a list or call from token $i on; lists inside it and added to it count, too
    my ($i) = @_; my (@w, $partly); my $depth = 0;
    while (($i = $next->($i)) < @$k && @w < 5000) {
      my $x = $k->[$i];
      if ($x->[0] eq ',') { $i++; next }
      if ($x->[0] eq '(') { if ($x->[1] eq '{') { $i = $skip->($i) } else { $depth++; $i++ } next }
      if ($x->[0] eq ')') {
        $i++; next if --$depth >= 0;
        my $j = $next->($i); last unless $x->[1] eq ']' && $j < @$k && $k->[$j][0] eq '+';
        $j = $next->($j + 1); last if $j >= @$k; $partly = 1 if $k->[$j][0] ne '('; $depth = 0; $i = $k->[$j][0] eq '(' ? $j + 1 : $j; $depth = 0; next;
      }
      if ($x->[1] eq '*' || $x->[1] eq '.') { $partly = 1; $i++; next }   # *args, ...args
      if ($x->[1] eq ';') { last }
      my $from = $i; my $w; ($w, $i) = $join->($i); $i++ if $i == $from;
      push @w, $w;
    }
    return (\@w, $partly);
  };
  for my $i (0 .. $#$k) {
    my ($type, $x) = @{$k->[$i]}; my $before = $i ? $k->[$i - 1] : ['', ''];
    if ($type eq 'i') {
      if ($x =~ /^sf(?:dx)?$/ && $before->[1] !~ /^(?:def|function|\.)$/ && $i < $#$k && $k->[$i + 1][0] eq '(') {   # a helper called sf: sf("data", "update", ...)
        my ($w, $partly) = $list->($i + 2); sf_command($w, $c, $partly ? 'partly' : '');
      }
      next unless $i + 2 < @$k;   # NAME = "text", NAME += "text"
      my $add = $k->[$i + 1][0] eq '+' ? 1 : 0; my $j = $i + 1 + $add;
      next unless $k->[$j][1] eq '=' && $j < $#$k && $k->[$j + 1][1] ne '=' && $before->[1] !~ /^[.,(]$/;
      my ($v) = $k->[$j + 1][0] eq 's' ? $join->($j + 1, 1) : (undef);
      if ($add && defined $v && defined $val{$x}) { $val{$x} .= $v; run_code($val{$x}, $c) if $val{$x} =~ /(?<![\w.-])sf(?:dx)?\s/ }
      elsif (defined $v && !exists $val{$x}) { $val{$x} = $v }
      else { $val{$x} = undef unless defined $v && $v eq ($val{$x} // '') }   # more than one value: unknown
      next;
    }
    next unless $type eq 's';
    my $j = $next->($i + 1); my $t = $value->($k->[$i]);
    my $first = called($k, $i);   # mlocal, make and scripts only where a call or list starts: prose names them too
    if ($t =~ /^(?:[^\s"']*\/)?sf(?:dx)?$/ && $j < @$k && $k->[$j][0] eq ',') { my ($w, $partly) = $list->($j); sf_command($w, $c, $partly ? 'partly' : ''); next }
    if ($first && $t =~ /^(?:$TOOL|[^"'\s]*$STEM)$/ && $j < @$k && $k->[$j][0] =~ /^[,)]$/) { my ($w) = $list->($j); program([$t, @$w], $c, {}); next }
    next if $before->[0] eq '+' || $before->[0] eq 's';   # joined to the string before it
    next if $t =~ /^\s*\|/;   # a Markdown table row; no command starts with |
    if ($t =~ /(?<![\w.-])sf(?:dx)?["']?\s/ || ($first && $t =~ /^(?:[^\n]*[;&|]\s*)?(?:$TOOL|[^"'\s]*$STEM)\b/)) { my ($all) = $join->($i, 1); run_code($all, $c) }
  }
  $bare =~ s/["',]/ /g;   # outside strings: perl's qw(...), or text the tokens above didn't fit
  for my $l (grep { /\bsf(?:dx)?\s+[a-z]/ } split /\n/, $bare) {
    my @w = split ' ', $l; for my $i (0 .. $#w) { sf_command([@w[$i + 1 .. $#w]], $c) if base($w[$i]) =~ /^sf(?:dx)?$/ }
  }
}
sub called { my ($k, $i) = @_; $i-- while $i > 0 && $k->[$i - 1][0] eq "\n"; return !$i || $k->[$i - 1][0] eq '(' }   # right after an opening bracket
sub base { my ($w) = @_; return $w if $w =~ /^\@salesforce\/cli/; $w =~ s{.*/}{}s; return $w }

sub walk {
  my ($nodes, $c) = @_;
  for my $i (0 .. $#$nodes) {
    my $n = $nodes->[$i];
    $n->{piped} = ($i < $#$nodes && $nodes->[$i + 1]{op} eq '|') ? 1 : 0;
    if ($n->{op} ne '|' && $n->{piped}) {   # a pipeline that ends up in a shell runs what the others print
      my $j = $i; $j++ while $j < $#$nodes && $nodes->[$j + 1]{op} eq '|';
      for my $k (reverse $i + 1 .. $j) {
        my ($p, $args) = resolve($nodes->[$k]{words});
        my $reads = reads_stdin($p, $args) or next;
        $_->{feeds} = [$reads, $args] for @$nodes[$i .. $k - 1]; last;
      }
    }
    walk($_, child($c)) for @{$n->{subs}};
    walk($_, child($c)) for map { @{$_->{subs} || []} } @{$n->{heredocs}};
    walk($n->{group}, child($c)) if $n->{group};
    command($n, $c);
  }
}
sub reads_stdin {   # 'shell' or 'text' when the program runs what it gets on stdin, '' when not
  my ($p, $args) = @_;
  return 'text' if $p =~ /^python[\d.]*$/ || $INTERP{$p} and !grep { !/^-.|^$/ || /^-[cemp]/ } grep { $_ ne '-' } @$args;
  return 'shell' if $p eq 'ssh';
  return '' unless $SHELL{$p};
  for (my $i = 0; $i < @$args; $i++) {
    my $x = $args->[$i]; return '' if $x =~ /^-\w*c/ || $x eq '-n'; return 'shell' if $x =~ /^-\w*s$/ || $x eq '-';
    if ($x =~ $SHELL_OPT) { $i++ } elsif ($x !~ /^[-+]/) { return '' }
  }
  return 'shell';
}

sub resolve {   # drops keywords, VAR=x and wrappers: (program, \@args, \%env, dir from env -C)
  my @w = @{$_[0]}; my (%env, $dir, $wrapped);
  while (@w) {
    my $x = $w[0];
    if ($x =~ /^(?:\{|\}|!|then|do|else|elif|if|while|until|time|done|fi|esac)$/) { shift @w; next }
    if ($x eq 'function') { splice @w, 0, 2; next }
    if ($x =~ /^([A-Za-z_]\w*)(\+?)=(.*)$/s) { $env{$1} = $2 ? "\${$1}$3" : $3; shift @w; next }
    my $b = base($x);
    last unless $WRAP{$b};
    return ('which', [], \%env, undef, '') if $b eq 'command' && ($w[1] // '') =~ /^-[vV]/;
    my $i = 1;
    while ($i < @w) {   # the first word it could run; skips the wrapper's own flags and their values
      if ($w[$i] =~ /^(?:-C|--chdir)$/) { $dir = $w[$i + 1]; $i += 2; next }
      if ($w[$i] =~ /^--chdir=(.*)/) { $dir = $1; $i++; next }
      if ($b eq 'env' && $w[$i] =~ /^([A-Za-z_]\w*)=(.*)$/s) { $env{$1} = $2; $i++; next }
      last if base($w[$i]) =~ $RUNNABLE || $w[$i] =~ $SCRIPT || $WRAP{base($w[$i])};
      # watch 'sf ...', parallel 'sf ...': one argument that a shell runs
      return ('eval', [@w[$i .. $#w]], \%env, $dir, 'yes') if $w[$i] =~ /^\s*(\S+)\s/ && (base($1) =~ $RUNNABLE || $b =~ /^(?:watch|g?xargs|parallel|script|screen|tmux)$/ && $w[$i] =~ /\b(?:sf|sfdx|make|mlocal|sh|bash)\b|scripts\/|steps\//);
      $i++;
    }
    $wrapped = $b =~ /xargs|parallel/ ? 'xargs' : $wrapped // 'yes';
    if ($i >= @w) { $i = 1; $i++ while $i < @w && $w[$i] =~ /^-/; splice @w, 0, $i; last }
    splice @w, 0, $i;
  }
  my $p = @w ? base(shift @w) : '';
  return ($p, \@w, \%env, $dir, $wrapped);
}

sub expand {   # puts the value of a variable assigned in this command where it stands alone as an argument
  my ($words) = @_; my @out; my $after_flag = 0;
  for my $w (@$words) {
    my $v = $w =~ /^\$\{?(\w+)(?:\[[\@*]\])?\}?$/ ? $var{$1} : undef;
    undef $v if $v && $after_flag && ($v->[0] // '') !~ /^-/;   # it is that flag's value; what starts with - are more flags
    if (!$v) { push @out, $w } elsif (@$v > 1 || index($w, '[') > 0) { push @out, @$v } else { push @out, split ' ', $v->[0] // '' }
    $after_flag = $w =~ /^--?[A-Za-z][\w-]*$/ ? 1 : 0;
  }
  return \@out;
}

sub is_org { return $known{$_[0]} || $_[0] =~ /^[^\s\@\/]+\@[^\s\@\/]+\.[^\s\@\/]+$/ }
sub target { my ($v, $label) = @_; $wrote = 1; fact('T', $v, $label) if length $v }
sub assign_vars {
  my ($n, $env, $alone, $c) = @_;
  for my $k (keys %$env) {
    push @org_assign, [$env->{$k}, "$k="] if $k =~ /^[A-Z_]*(?:ORG|ORG_ALIAS|USERNAME)$/;
    next unless $alone;
    my $old = $var{$k}; my $adds = 0;
    $adds = $env->{$k} =~ s/\$(?:\{$k\}|$k\b)/$old->[0]/g if $old && @$old == 1 && length($env->{$k}) < 10000;   # X="$X more", X+=more
    push @{$was{$k}}, $env->{$k}; $c->{env}{$k} = $env->{$k};
    if ($adds && $n->{op} !~ /^(?:&&|\|\|)$/) { $var{$k} = [$env->{$k}]; next }
    $var{$k} = exists $var{$k} || $n->{op} =~ /^(?:&&|\|\|)$/ ? undef : [$env->{$k}];
  }
  for my $k (keys %{$n->{arrays}}) { $var{$k} = exists $var{$k} && !$var{$k} ? undef : [@{$var{$k} || []}, @{$n->{arrays}{$k}}] }
}

sub command {
  my ($n, $c) = @_;
  my $words = expand($n->{words});
  my ($p, $args, $env, $dir, $wrapped) = resolve($words);
  assign_vars($n, $env, $p eq '', $c);
  for my $f (@{$n->{files}}) { default_org_file() if $f =~ /\.sf\/config\.json$|\.sfdx\/sfdx-config\.json$/ }
  my $feeds = $n->{feeds};
  for my $h (@{$n->{heredocs}}) {
    my $how = $feeds ? $feeds->[0] : reads_stdin($p, $args);
    if (!$how && !$DATA{$p}) { $how = grep({ $SHELL{base($_)} } @$args) ? 'shell' : 'text' }
    if ($how eq 'shell') { run_code($h->{body}, $c) }
    elsif ($how) { run_program_text($h->{body}, $c) }
    else { for my $f (@{$n->{files}}, $p eq 'tee' ? @$args : ()) { last if written($f, $h->{body}, $c) } }
  }
  return if $p eq '' && !%$env;
  my $in = $c;
  if (%$env || defined $dir) { $in = child($c); $in->{env}{$_} = $env->{$_} for keys %$env; $in->{stack} = $c->{stack}; change_dir($dir, $in, 1) if defined $dir }
  if ($p =~ /^(?:cd|pushd|popd)$/) { folder_command($p, $args, $n, $c); return }
  if ($p eq 'for' || $p eq 'select') { my ($name, undef, @v) = @$args; $loop{$name // ''} = \@v; $var{$name // ''} = undef; return }
  if ($p =~ /^(?:export|declare|typeset|readonly|local)$/) {
    my %e = map { /^([A-Za-z_]\w*)=(.*)$/s ? ($1 => $2) : () } @$args; assign_vars($n, \%e, 1, $c); return;
  }
  if ($feeds && $DATA{$p}) {   # cat script | bash, echo "..." | bash
    if ($feeds->[0] eq 'shell') {
      run_code($_, $c) for grep { /\s/ } @$args;
      program([@$args], $in, { data => 1 }) if $p =~ /^(?:echo|printf)$/;
    } else { run_program_text($_, $c) for grep { /\s/ } @$args }
    script($_, [grep { !/^-/ } @{$feeds->[1]}], $in) for grep { $_ =~ $SCRIPT } @$args;
    return;
  }
  if ($p =~ /^\$\{?(\w+)\}?$/ && $loop{$1}) { run_code(join(' ', $_, @$args), $in) for grep { !/^\$/ } @{$loop{$1}}; return }
  if ($p =~ /^\$\{?(\w+)\}?$/ && $was{$1}) { my %u; run_code(join(' ', $_, @$args), $in) for grep { !/^\$/ && !$u{$_}++ } @{$was{$1}}; return }   # more than one value: check each
  program([$p, @$args], $in, { path => full_name($words, $p), wrapped => $wrapped // '', files => $n->{files} });
}
sub full_name { my ($words, $p) = @_; for (@$words) { return $_ if base($_) eq $p } return $p }
sub written {   # text that goes to a file: true when that file is a script
  my ($f, $text, $c) = @_; my $k = is_code_file($f) or return 0;
  if ($f =~ /\.(?:py|[mc]?[jt]s)$/) { run_program_text($text, $c) } else { run_code($text, $c, nocd => $k == 1) }
  return 1;
}
# 0 = a document, 1 = a script, 2 = a script that this command also runs
sub is_code_file {
  my ($f) = @_; my $b = quotemeta base($f);
  return 2 if $cmd =~ /(?:\b(?:ba|z|da|k)?sh|\bsource|(?:^|[\s;&|])\.|\bpython[\d.]*|\bnode|\btsx)\s+(?:-\w+\s+)*["']?[^\s"';|&]*$b(?=$|[\s"';|&)])/m;
  return $cmd =~ /(?:^|[\s;&|(])["']?[^\s"';|&>]*\/$b["']?(?=$|[\s;|&)])[^\n]*(?![^\n]*<<)/m && $f !~ /\.\w+$/ ? 2 : 1 if $f =~ $SCRIPT || $f !~ /\.\w+$|^\/dev\//;
  return 0;
}

sub program {   # $w = program and arguments
  my ($w, $c, $o) = @_;
  my ($p, @a) = @$w; $p = base($p); my $path = $o->{path} // $w->[0];
  if (grep { /^DEMO_(?:ORG|KIT|OUT|DRY|CONFIRM_SHARED)$/ } keys %{$c->{env}} and !$DATA{$p}) { demo(\@a, $c); return }
  if ($p =~ /^(?:sf(?:dx)?|\@salesforce\/cli(?:\@.*)?)$/) { sf_command(\@a, $c, $o->{wrapped}); return }
  if ($p eq 'sf-demo') { demo(\@a, $c); return }
  if ($p eq 'mlocal') { mlocal(\@a, $c); return }
  if ($p =~ /^g?make$/) { make(\@a, $c); return }
  if ($p eq 'eval') { if ("@a" =~ /^\$/) { run_code("@a", $c) } elsif ($depth < 12) { $depth++; walk(parse("@a"), $c); $depth-- } return }
  if ($SHELL{$p}) {
    for (my $i = 0; $i < @a; $i++) {
      return if $a[$i] eq '-n';
      if ($a[$i] =~ $SHELL_OPT) { $i++; next }
      if ($a[$i] =~ /^-\w*c\w*$/) { $i++; $i += $a[$i] =~ $SHELL_OPT ? 2 : 1 while $i < @a && $a[$i] =~ /^[-+]/; run_code($a[$i] // '', $c); return }
      next if $a[$i] =~ /^[-+]/;
      script($a[$i], [@a[$i + 1 .. $#a]], $c); return;
    }
    return;   # it reads stdin: command() handles the heredoc and the pipe
  }
  if ($p eq 'source' || $p eq '.') { script($a[0], [@a[1 .. $#a]], $c) if @a; return }
  if ($p =~ /^python[\d.]*$/ || $INTERP{$p}) {
    my $i = 0;
    while ($i < @a) {
      return if $p =~ /^python/ && $a[$i] eq '-m';
      if ($a[$i] =~ /^(?:-c|-e|-p|-pe|--eval|--print)$/) {
        run_program_text($a[$i + 1] // '', $c);
        if (($a[$i + 1] // '') =~ /argv/i) {   # it runs its own arguments: perl -e 'alarm 60; exec @ARGV' sf ...
          my @rest = @a[$i + 2 .. $#a]; shift @rest while @rest && $rest[0] =~ /^(?:--|\d+)$/;
          program(\@rest, $c, {}) if @rest;
        }
        return;
      }
      if ($a[$i] =~ /^(?:-W|-X|-r|--require|--import|--loader)$/) { $i += 2; next }
      last unless $a[$i] =~ /^-/; $i++;
    }
    script($a[$i], [@a[$i + 1 .. $#a]], $c) if $i < @a;
    return;
  }
  if ($path =~ $SCRIPT && !$DATA{$p}) { script($path, \@a, $c); return }
  if ($DATA{$p}) {
    return if $o->{data};
    default_org_file() if $p =~ /^(?:cp|mv|tee|ln)$/ && grep { /\.sf\/config\.json$|\.sfdx\/sfdx-config\.json$/ } $p eq 'tee' ? @a : $a[-1] // '';
    # find -exec and a few git subcommands run other programs; echo can write a script
    my $runs = ($p =~ /^(?:find|fd)$/ && grep { /^(?:-exec|-execdir|-ok|-x|-X|--exec)$/ } @a) || ($p eq 'git' && grep { /^(?:bisect|rebase|submodule|filter-branch)$/ } @a)
            || ($p =~ /^g?awk$/ && grep { /system\s*\(/ } @a);
    if (!$runs) {
      return unless $p =~ /^(?:echo|printf)$/;
      for my $f (@{$o->{files} || []}) { written($f, $_, $c) for grep { /\s/ } @a }
      return;
    }
  }
  for my $i (0 .. $#a) {   # a program this doesn't know: it may run its arguments
    my $b = base($a[$i]);
    if ($b =~ /^(?:sf(?:dx)?|mlocal)$/ || ($b =~ /^(?:g?make|(?:ba|z)?sh)$/ && $DATA{$p})) { program([@a[$i .. $#a]], $c, {}); return }
    run_code($a[$i], $c) if $a[$i] =~ /\s/ && $a[$i] =~ /sf|make|mlocal|script|steps\//;
  }
}

# ---- folders and the default org ---------------------------------------------------------------------
sub folder_command {
  my ($p, $args, $n, $c) = @_;
  return if $c->{nocd};
  return if $n->{piped};                                     # runs in its own process
  my ($d) = grep { !/^-[A-Za-z]+$/ && $_ ne '--' } @$args;
  if ($p eq 'popd') { my $old = pop @{$c->{stack}}; $c->{dirs} = $old if $old; return }
  push @{$c->{stack}}, [@{$c->{dirs}}] if $p eq 'pushd';
  change_dir($d // '~', $c, $n->{op} =~ /^(?:;|)$/);
}
sub change_dir {   # $sure = it always runs, so the old folder no longer applies
  my ($d, $c, $sure) = @_; my (@new, @try);
  if ($d eq '-') { @new = @{$c->{seen}}; $sure = 0 }
  else {
    if ($d =~ /^\$\{?(\w+)\}?(\/.*)?$/ && ($var{$1} || $loop{$1} || $1 eq 'HOME' || $1 eq 'PWD')) {
      my ($name, $rest) = ($1, $2 // '');
      @try = map { "$_$rest" } $name eq 'HOME' ? $ENV{HOME} : $name eq 'PWD' ? '.' : $var{$name} ? "@{$var{$name}}" : map { /[*?]/ ? (glob($_))[0 .. 4] : $_ } @{$loop{$name}};
      @try = grep { defined } @try; $sure = 0 if @try > 1;
    } else { @try = ($d) }
    for my $t (@try) {
      $t =~ s/^~(?=\/|$)/$ENV{HOME}/; $t =~ s/^\$\(git rev-parse --show-toplevel\)/./;   # same lookup: it walks up from here
      if ($t =~ /[\$`]/) { push @new, '?'; next }
      for my $from ($t =~ /^\// ? '/' : @{$c->{dirs}}) { my $x = $from eq '?' ? '?' : clean($t =~ /^\// ? $t : "$from/$t"); push @new, $x; $sure = 0 if $x ne '?' && !-d $x }
    }
  }
  my %u; $c->{dirs} = [grep { !$u{$_}++ } @new, $sure && @new ? () : @{$c->{dirs}}];
  my %v; $c->{seen} = [grep { !$v{$_}++ } @{$c->{seen}}, @{$c->{dirs}}];
  $#{$c->{$_}} = $MAX_DIRS for grep { @{$c->{$_}} > $MAX_DIRS + 1 } qw(dirs seen);   # one too many is enough to ask
}
sub clean { my @o; for (split m{/}, $_[0]) { next if $_ eq '' || $_ eq '.'; if ($_ eq '..') { pop @o } else { push @o, $_ } } return '/' . join '/', @o }
my %default;
sub configured_org {   # .sf/config.json in this folder or above it
  my ($d) = @_; my @way; my $org;
  while (1) {
    if (exists $default{$d}) { $org = $default{$d}; last }
    push @way, $d; $org = read_config("$d/.sf/config.json"); last if length $org || $d !~ s{/[^/]*$}{};
  }
  $default{$_} = $org for @way;
  return $org;
}
sub read_config { open my $f, '<', $_[0] or return ''; local $/; my $t = <$f> // ''; return $t =~ /"target-org"\s*:\s*"([^"]*)"/ ? $1 : '' }
sub default_org {
  my ($c) = @_; $wrote = 1;
  for my $k (qw(SF_TARGET_ORG SFDX_TARGET_ORG SFDX_DEFAULTUSERNAME SF_DEFAULTUSERNAME)) {
    my $v = $c->{env}{$k} // $ENV{$k} // ''; if (length $v) { target($v, $k); return }
  }
  if (@{$c->{dirs}} > $MAX_DIRS) { ask_for('this writes to the default org after moving through too many folders to check. Name the org with -o, or confirm it is a local scratch org.'); return }
  for my $d (@{$c->{dirs}}) {
    if ($d eq '?') { ask_for('this writes to the default org of a directory that comes from a variable, so it cannot be checked. Name the org with -o, or confirm it is a local scratch org.'); next }
    my $o = configured_org($d); $o = read_config("$ENV{HOME}/.sf/config.json") unless length $o;
    if (length $o) { target($o, 'the default org') }
    else { ask_for('this writes to a Salesforce org but no target org could be resolved. Confirm the target is a local scratch org.') }
  }
}
sub default_org_file { ask_for('this changes the default org, which redirects every later command that names none. Confirm you want that.') }

# ---- programs ----------------------------------------------------------------------------------------
sub org_flags {   # every org a flag names; $names = the long flags, $short = the letters
  my ($a, $names, $short) = @_; my @v;
  for my $i (0 .. $#$a) {
    if ($a->[$i] =~ /^--(?:$names)(?:=(.*))?$/s || $a->[$i] =~ /^-[$short]()$/ || $a->[$i] =~ /^-[$short]=?([^-=].*)$/s) {
      my $v = defined $1 && length $1 ? $1 : $a->[$i + 1]; push @v, $v // '';
    }
  }
  return @v;
}
sub sf_command {
  my ($a, $c, $wrapped) = @_; my @verb;
  my $n = 0;   # arguments that belong to the command's name
  for (@$a) { last unless /^[a-z][a-z0-9-]*(?::[a-z0-9-]+)*$/i && $n < 7; push @verb, [map { lc } split /:/]; $n++ }
  my ($kind, $used, @all) = ('', 0); my @sorted;
  for my $i (0 .. $#verb) {
    push @all, @{$verb[$i]}; shift @all while @all && $all[0] =~ /^(?:force|texei)$/;
    my $k = $KIND{join ' ', sort @all}; ($kind, $used) = ($k, $i + 1) if $k;
  }
  if (!$kind) {   # not in the lists
    return unless @all > 1 && grep { $VERB{$_} } @all and $all[0] !~ /^(?:generate|template|schema|cmdt|plugins|dev|lightning|flow|scanner|code-analyzer|help|which|search)$/;
    ($kind, $used) = ('write', 1);
  }
  return if $kind eq 'read' || grep { $_ eq '--help' } @$a;
  my @rest = @$a[$used .. $#$a];
  if ($kind eq 'login') {
    ask_for('this login changes the default org, which redirects every later command that names none. Confirm you want that, or log in without --set-default.')
      if grep { /^(?:-[dp]*s[a-z]*|--set-default|--setdefaultusername)$/ } @rest;
    for my $i (0 .. $#rest) { my $v = $rest[$i] =~ /^(?:-[dps]*a|--alias|--setalias)$/ ? $rest[$i + 1] : $rest[$i] =~ /^(?:-a|--alias=|--setalias=)(.+)$/ ? $1 : undef; fact('L', $v) if defined $v }
    return;
  }
  if ($kind eq 'hub') {
    ask_for("@all[0 .. 2]" =~ /^package version (?:create|promote)/ ? 'package version builds run on the shared Dev Hub. Confirm this build is intended.'
      : 'this changes packages or snapshots on the shared Dev Hub. Confirm it is intended.'); return;
  }
  if ($kind eq 'config') {
    for my $i (0 .. $#rest) { target($1 // $rest[$i + 1] // '', 'config set') if $rest[$i] =~ /^(?:target-org|defaultusername)(?:=(.*))?$/s }
    return;
  }
  if ($kind eq 'unset') { default_org_file() if grep { /^(?:target-org|defaultusername)$/ } @rest; return }
  if ($kind eq 'alias') {
    my @pos = grep { !/^-/ } @rest; my @pairs = grep { /=/ } @pos;
    target(/=(.*)/s ? $1 : $_, 'alias set') for @pairs ? @pairs : @pos > 1 ? $pos[-1] : ();
    return;
  }
  return if $kind eq 'tail' && grep { $_ eq '--skip-trace-flag' } @rest;   # reads only
  if ($kind eq 'api') {
    my $t = join ' ', map { length > 100000 ? substr($_, 0, 100000) : $_ } @rest;
    my ($m) = org_flags(\@rest, 'method', 'X'); my ($body) = org_flags(\@rest, 'body', 'b');
    ($body) = @{$var{$1}} if ($body // '') =~ /^\$\{?(\w+)\}?$/ && $var{$1};
    my $unread = ($m // '') =~ /[\$`]/ || ("@all" =~ /graphql/ && defined $body && ($body =~ /^\$|\bmutation\b/i || $body !~ /[\s{]/));   # a variable, or a file
    return unless $unread || $t =~ /(?:--method|-X)[= ]*(?:POST|PUT|PATCH|DELETE)\b/i || $t =~ /\bmutation\b/i || grep { /^(?:-f|--file)(?:=|$)/ } @rest;   # the file can set the method
  }
  my @orgs = $kind eq 'pipeline' ? org_flags(\@rest, 'devops-center-username', 'c') : org_flags(\@rest, 'target-org|org|targetusername', 'ou');
  $wrote = 1;
  ask_for('the org flag has no value here, so the target cannot be checked. Confirm it is a local scratch org.') if grep { !length } @orgs;
  target($_, 'a target flag') for @orgs;
  return if @orgs;
  # No org named. Flags can still come from a variable, a function's arguments, a file or xargs.
  my ($unknown, $elsewhere) = ('', ($wrapped // '') =~ /^(?:xargs|partly)$/ || $cmd =~ /\$[\@*]|\[[\@*]\]/);
  for my $i (0 .. $#rest) {
    next unless $rest[$i] =~ /^\$/; next if $rest[$i] =~ /^\$(?:[\@*]|\(|\{[\@*])/ || ($i && $rest[$i - 1] =~ /^--?[A-Za-z][\w-]*$/ && $rest[$i - 1] !~ $BOOLEAN);
    $rest[$i] =~ /^\$\{?(\w+)/; $unknown = $rest[$i] unless $var{$1 // ''};
  }
  ask_for("its flags come from a variable ('$unknown'), so the target org cannot be checked. Confirm it is a local scratch org.") if $unknown;
  ask_for('its flags come from files (--flags-dir), so the target org cannot be checked. Confirm it is a local scratch org.') if grep { /^--flags-dir/ } @rest;
  if ($elsewhere) { while ($cmd =~ /(?:--target-org|--org|--targetusername|-o|-u)["']?[=\s,]+["']?([\w\@.-]+)/g) { target($1, 'a target flag') if is_org($1) } }
  default_org($c);
}
sub demo {
  my ($a, $c) = @_; $wrote = 1;
  my @o = org_flags($a, 'target-org|org|targetusername', 'ou'); push @o, $c->{env}{DEMO_ORG} if length($c->{env}{DEMO_ORG} // '');
  ask_for('the org flag has no value here, so the target cannot be checked. Confirm it is a local scratch org.') if grep { !length } @o;
  target($_, 'a target flag') for @o; fact('O') unless @o;
}
sub mlocal {
  my ($a, $c) = @_; my ($step) = grep { !/^-/ } @$a; $step //= '';
  my $var = $step =~ /[\$`]/;
  if ($step =~ /^\$\{?(\w+)\}?$/ && $loop{$1}) { my @known = grep { !/^\$/ } @{$loop{$1}}; mlocal([$_], $c) for @known; return if @known == @{$loop{$1}} }
  return unless $var || $step =~ /^(?:all|perm|permissions|cert|creds|credentials|data|fix|fixups|sync|student|reset)$/;
  return if $step =~ /^(?:data|fix|fixups|all)$/ && grep { $_ eq '--dry-run' } @$a;   # the only steps that have it
  mlocal_org($c); fact('S') if $var || $step =~ /^(?:all|sync|student|reset)$/;
}
sub mlocal_org { my ($c) = @_; $wrote = 1; fact('M', $c->{env}{ORG_ALIAS} // $ENV{ORG_ALIAS} // '') }
sub make {
  my ($a, $c) = @_; my ($named, $write) = (0, 0); my $in = child($c); my $skip = 0;
  $a = [map { my $x = $_; $x =~ /^\$\{?(\w+)\}?$/ && $loop{$1} ? @{$loop{$1}} : $x } @$a];
  return if grep { /^(?:-\w*n\w*|--dry-run|--just-print|--recon|-q|--question|--version|--help)$/ } @$a;
  for my $i (0 .. $#$a) {
    my $x = $a->[$i]; if ($skip) { $skip = 0; next }
    if ($x =~ /^(?:-C|--directory)$/) { change_dir($a->[$i + 1] // '.', $in, 1); $skip = 1; next }
    if ($x =~ /^(?:-C|--directory=)(.+)/) { change_dir($1, $in, 1); next }
    if ($x =~ /^-[fIoWjl]$/) { $skip = 1 if ($a->[$i + 1] // '') !~ /^[a-z-]+$/; next }
    next if $x =~ /^-/;
    if ($x =~ /^([\w.-]+)[:?+]?=(.*)$/s) { my ($k, $v) = ($1, $2); push @{$in->{args}}, [$k, $v]; next }
    fact('S'), $wrote = 1 if $x eq 'sync-local-data';
    # the package targets: build and upgrade make a version on the Dev Hub, test deploys to o=
    my $package = grep { /^p=/ } @$a, map { "$_=" } grep { $_ eq 'p' } keys %{$c->{env}};
    ask_for('package version builds run on the shared Dev Hub. Confirm this build is intended.') if $x =~ /core-package-build|core-upgrade/ || ($package && $x =~ /^(?:build|build-validate|upgrade)$/);
    $write = 1 if $package && $x eq 'test' && grep { /^o=/ } @$a, map { "$_=" } keys %{$c->{env}};
    $write = 1 if $x =~ /deploy|push|sync|start|seed|load|import|assign|install|setup|data|delete|^test-(?:class|method)$|^\$/;
  }
  return unless $write;
  $wrote = 1;
  for (@{$in->{args} || []}) { my ($k, $v) = @$_; if ($k =~ /^o(?:rg)?$/i || $k =~ /(?:ORG|ORG_ALIAS|USERNAME)$/ || is_org($v)) { target($v, "$k="); $named = 1 } }
  $named = 1 if org_env($in);
  default_org($in) unless $named;
}
sub org_env {   # ORG=x in front of the command or exported before it
  my ($c) = @_; my $n = 0;
  for my $k (grep { /^[A-Z_]*(?:ORG|ORG_ALIAS|USERNAME)$|^o(?:rg)?$/ } keys %{$c->{env}}) { next if $k =~ /^SF/; target($c->{env}{$k}, "$k="); $n++ }
  return $n;
}
sub script {   # a script file that is run, whatever runs it
  my ($f, $a, $c) = @_; return unless defined $f;
  if ($f =~ /^\$\{?(\w+)\}?$/) { if (my $v = $var{$1} || $loop{$1}) { script($_, $a, $c) for grep { !/^\$/ } @$v; return } }
  $f =~ s/\$(?:\{(\w+)\}|(\w+))/my $v = $var{$1 \/\/ $2}; $v && @$v == 1 ? $v->[0] : $&/ge;
  return if base($f) eq 'org-queries.sh';   # ours; it refuses anything but reads
  if ($f =~ $STAGING_SCRIPT) { fact('S'); $wrote = 1 }
  if ($f =~ /(?:^|\/)mlocal\/steps\/[0-8]|^(?:\.\/|\$\{?\w+\}?\/)?steps\/[0-8]\d-[\w-]+\.(?:bash|py|mjs)$|^(?:\.\/)?[0-8]\d-(?:permissions|cert|credentials|data|fixups|student|sync)\.(?:bash|py|mjs)$/) {
    mlocal_org($c); fact('S') if $f =~ /(?:^|\/)[67]\d-[\w-]+\.bash$/; return;   # the steps have no --dry-run of their own
  }
  if (base($f) eq 'mlocal') { mlocal($a, $c); return }
  if ($f =~ /\/demo\/[^\/]+\.m?js$|demo-kit\.m?js$/) { demo($a, $c); return }
  my $shell = $f =~ /\.(?:bash|sh|zsh)$/; my $repo = $f =~ /(?:^|\/)scripts\//; my $named = 0;
  my @o = org_flags($a, 'target-org|org|targetusername', 'ou');
  my @long = org_flags($a, 'target-org|org|targetusername', "\0");
  if ($shell && $repo) { target($_, 'a target flag'), $named = 1 for @o }
  else { target($_, 'a target flag'), $named = 1 for grep { length } $repo ? @long : (), grep { $known{$_} } @o }   # elsewhere -o and -u mean other things
  for my $x (@$a) {
    next if $x =~ /^-/ || $x eq '';
    if ($x =~ /^(\w+)=(.*)$/s) { my ($k, $v) = ($1, $2); if ($k =~ /^o(?:rg)?$/i || $k =~ /(?:ORG|ORG_ALIAS|USERNAME)$/) { target($v, "$k="); $named = 1 } next }
    if ($shell && $repo ? is_org($x) : $known{$x}) { target($x, 'a script argument'); $named = 1 }
    elsif ($shell && $repo && $x =~ /[\$`]/) { target($x, 'a script argument') }
  }
  org_env($c) if $repo && !$shell;
  return unless $repo && $shell;   # most Node and Python scripts only touch files: one that names no org is not taken for a write
  $named = 1 if org_env($c); $wrote = 1;
  default_org($c) unless $named;
}

walk(parse($cmd), { dirs => [clean($start)], seen => [clean($start)], stack => [], env => {}, nocd => 0 });
if ($wrote) { target($_->[0], $_->[1]) for @org_assign }
print "ok\n";
