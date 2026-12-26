
use ./lib.nu *;



export def sync [
    --only (-o): list<string>,
    --exclude (-e): list<string>,
    --this (-t)
    --fresh (-f),
    --all-worlds (-a),
] {
    let only = $only | if ($this) {
        default []
        | append (^git rev-parse --show-toplevel | path basename)
    } else { $in };
    let config = getConfig;
    let syncWorlds = if ($all_worlds) {
        let o = retrieveSyncWorlds $config;
        print -en $"(ansi blue)Syncing to worlds:\n(ansi reset)(ansi white)($o | each {$"- ($in)"} | to text)(ansi reset)";
        $o
    } else {
        let world = getWorkingWorld -p;
        if ($world | is-empty) { return null };
        print -e $"(ansi blue)Syncing to working world: (ansi reset)(ansi white)($world)(ansi reset)(ansi yellow)\n \(($ENV_SYNC_WORLD) environment variable is set)(ansi reset)";
        [($world)]
    };
    $syncWorlds | par-each -k {|worldDir|
        cd $worldDir;
        let allRefs = readSyncFileHere $config;
        let selectedRefs = $allRefs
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
        | difference ($allRefs | get name | path expand);
        cd $worldDir;
        let sources = $selectedRefs | par-each -k {|ref|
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
        let options = retrieveSyncWorlds $config;
        $options | input list -f;
    };
    load-env {
        $ENV_SYNC_WORLD: $value
    }
}

export def "world path" []: nothing -> oneof<nothing, string> {
    getWorkingWorld -p
}

export def "world show" []: nothing -> oneof<nothing, record<world: string, packs: list<DatapackReference>>> {
    getWorkingWorld -p
    | if ($in | is-empty) { null } else {
        let world = $in;
        let config = getConfig;
        cd $world;
        let packs = readSyncFileHere $config;
        {
            world: $world,
            packs: $packs,
        }
    }
}

export def "world edit" [
    --add (-a): oneof<string, list<string>>,
    --remove (-r): oneof<string, list<string>>,
]: nothing -> oneof<nothing, record<world: string, packs: list<DatapackReference>>> {
    getWorkingWorld -p
    | if ($in | is-empty) { null } else {
        let world = $in;
        let config = getConfig;
        let addRefs = $add | default -e []
        | if ($in | describe) == 'string' { split row ',' } else {$in}
        | each { parseSyncLine $config };
        let removes = $remove | default -e []
        | if ($in |describe) == 'string' { split row ',' } else {$in};
        cd $world;
        editSyncFileHere $config $addRefs $removes;
        world show
    }
}
export def "config path" [] { $CONFIG_FILE }

export alias this = sync -t;

