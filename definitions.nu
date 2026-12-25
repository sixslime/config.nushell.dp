
use ./lib.nu *;



export def sync [
    --only (-o): list<string>,
    --exclude (-e): list<string>,
    --this (-t)
    --fresh (-f),
    --ignore-env (-i),
] {
    if ($ignore_env) {
        hide-env ...$READ_ENVIRONMENT_VARIABLES
    };

    let only = $only | if ($this) {
        default []
        | append (^git rev-parse --show-toplevel | path basename)
    } else { $in };
    let config = getConfig;
    let syncWorlds = if (getWorkingWorld | is-empty) {
        let o = retrieveSyncWorlds $config;
        print -en $"(ansi blue)Syncing to worlds:\n(ansi reset)(ansi white)($o | each {$"- ($in)"} | to text)(ansi reset)";
        $o
    } else {
        let world = getWorkingWorld;
        print -e $"(ansi blue)Syncing to working world: (ansi reset)(ansi white)($world)(ansi reset)(ansi yellow)\n \(($ENV_SYNC_WORLD) environment variable is set)(ansi reset)";
        [($world)]
    };
    $syncWorlds | par-each -k {|worldDir|
        cd $worldDir;
        let packRefs = readSyncFileHere $config;
        | if ($only != null) {
            where { $in.name in $only }
        } else { $in }
        | if ($exclude != null) {
            where { $in.name not-in $exclude }
        } else { $in };
        # get removals:
        cd datapacks;
        let toRemove = glob -D */pack.mcmeta
        | path dirname
        | difference ($packRefs | get name | path expand);
        cd $worldDir;
        let sources = $packRefs | par-each -k {|ref|
            $ref
            | resolveSource $config
            | if ($in | is-not-empty) { { found: $in } } else { { not_found: $ref } }
        };
        let foundSources = $sources | each { get -o found };
        let notFoundSources = $sources | each { get -o not_found };
        # remove:
        $toRemove | par-each {|path|
            rm -rfp $path;
        };
        # install:
        $foundSources | par-each -k {
            installDatapackHere $config $fresh;
        };
        {
            world: $worldDir,
            removed: ($toRemove | path basename),
            synced: $foundSources,
            no_source_found: $notFoundSources,
        }
    }
}

export def --env "world set" [
    value?: string,
] {
    let config = getConfig;
    let value = $value
    | default {
        let options = retrieveSyncPaths $config | each { path dirname };
        $options | input list -f;
    };
    load-env {
        $ENV_SYNC_WORLD: $value
    }
}

export def "world path" [

]: nothing -> oneof<nothing, string> {
    getWorkingWorld -p
}

export def "config path" [] { $CONFIG_FILE }

export alias this = sync -t;

