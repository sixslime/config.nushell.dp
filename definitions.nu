
use ./lib.nu *;

export def sync [
    --only (-o): list<string>,
    --exclude (-e): list<string>,
    --this (-t)
    --fresh (-f),
] {
    let only = $only | if ($this) {
        default []
        | append (^git rev-parse --show-toplevel | path basename)
    } else { $in };
    let config = getConfig;
    let syncWorldDirs = retrieveSyncPaths $config | each { path dirname };
    print $"(ansi blue)Syncing to worlds:\n($syncWorldDirs | to text)(ansi reset)"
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