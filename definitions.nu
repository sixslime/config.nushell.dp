
use ./lib.nu *;

# sync - will only sync to this world if set, regardless of config.
const ENV_SYNC_WORLD = 'DP_SYNC_WORLD_PATH';
const READ_ENVIRONMENT_VARIABLES = [
    $ENV_SYNC_WORLD
];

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
    let syncWorldDirs = if ($env | get -o $ENV_SYNC_WORLD | is-empty) {
        let o = retrieveSyncPaths $config | each { path dirname };
        print -e $"(ansi blue)Syncing to worlds:\n($o | to text)(ansi reset)";
        $o
    } else {
        let world = $env | get -o $ENV_SYNC_WORLD;
        print -e $"(ansi yellow)Syncing to working world: (ansi reset)(ansi white)($world)(ansi reset)(ansi yellow)\n \(($ENV_SYNC_WORLD) environment variable is set)(ansi reset)";
        [$world]
    };
    $syncWorldDirs | par-each -k {|worldDir|
        cd $worldDir;
        let packRefs = readSyncFileHere $config;
        | if ($only != null) {
            where { $in.name in $only }
        } else { $in }
        | if ($exclude != null) {
            where { $in.name not-in $exclude }
        } else { $in };
        let toRemove = glob -D */pack.mcmeta
        | path dirname
        | difference ($packRefs | get name | path expand);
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
    let value = $value
    | default {
        let config = getConfig;
        let options = retrieveSyncPaths $config | each { path dirname };
        $options | input list -f;
    };
    load-env {
        $ENV_SYNC_WORLD: $value
    }
}

export def "config-path" [] { $CONFIG_FILE }

export alias this = sync -t;

