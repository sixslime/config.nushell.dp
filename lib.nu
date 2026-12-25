
const LOCAL_DIR = (path self ./.local);

# sync - will only sync to this world if set, regardless of config.
export const ENV_SYNC_WORLD = 'DP_SYNC_WORLD_PATH';
export const READ_ENVIRONMENT_VARIABLES = [
    $ENV_SYNC_WORLD
];
export const CONFIG_FILE = [$LOCAL_DIR, 'config.toml'] | path join;

# config types:
export type ConfigMeta = record<wildcard: string>;
export type ConfigSyncDatapacks = record<sources: list<record>, default_branch: string, use_local_branch: bool>;
export type ConfigSyncWorlds = record<dirs: list<string>, singles: list<string>>;
export type ConfigSyncFile = record<filename: string, branch_separator: string>;
export type ConfigSync = record<datapacks: ConfigSyncDatapacks, worlds: ConfigSyncWorlds, file: ConfigSyncFile>;
export type Config = record<meta: ConfigMeta, sync: ConfigSync>;

# other types:
export type DatapackReference = record<name: string, branch: oneof<nothing, string>>;
export type ResolvedDatapackSource = record<name: string, url: string, branch: string>

const DEFAULT_CONFIG: Config = {
    meta: {
        wildcard: '*',
    },
    sync: {
        datapacks: {
            sources: [],
            default_branch: 'main',
            use_local_branch: true,
        },
        worlds: {
            dirs: [],
            singles: [],
        },
        file: {
            filename: '.dpsync',
            branch_separator: '#',
        },
    },
};

def isAbsoluteLocalPath []: string -> bool {
    let parsed = $in | path parse;
    ($parsed.prefix | str ends-with ':') or ($parsed.parent | str starts-with '/')
}

def tryPullInstallHere [config: Config]: ResolvedDatapackSource -> bool {
    let source = $in;
    if ($source.name | path type) != 'dir' { return false }
    cd $source.name;
    try {
        if (^git remote get-url origin) != $source.url { return false }
        ^git fetch -q;
        ^git switch -q -C $source.branch $"origin/($source.branch)";
        return true
    }
    false
}

def cloneInstallHere [config: Config]: ResolvedDatapackSource -> nothing {
    let source = $in;
    rm -rfp $source.name;
    ^git clone -q -b $source.branch $source.url $source.name;
}

export def parseSyncLine [config: Config]: string -> DatapackReference {
    split column $config.sync.file.branch_separator name branch
    | first
    | default null branch
}

export def serializeReference [config: Config]: DatapackReference -> string {
    let ref = $in;
    [$ref.name, $ref.branch]
    | where ($in | is-not-empty)
    | str join $config.sync.file.branch_separator
}
# throws error if config invalid:
export def validateConfig []: Config -> Config {
    let config = $in;
    if ($config.meta?.wildcard? | is-empty) {
        error make "meta.wildcard cannot be empty."
    };
    if ($config.sync?.worlds?.dirs? | is-empty) and ($config.sync?.worlds?.singles? | is-empty) {
        error make "sync configuration does not specify any world directories (sync.worlds.{dirs|singles})"
    };
    if ($config.sync?.datapacks?.sources? | is-empty) {
        error make "sync configuration does not specify any datapack sources (sync.datapacks.sources)"
    };
    if ($config.sync?.file?.filename? | is-empty) {
        error make "sync.file.filename cannot be empty"
    };
    if ($config.sync?.file?.filename? | isAbsoluteLocalPath) {
        error make "sync.file.filename must be a relative path"
    }
    if ($config.sync?.file?.branch_separator? | is-empty) {
        error make "sync.file.branch_separator cannot be empty"
    };
    $config.sync.datapacks.sources
    | each {
        let entry = $in;
        let errormsg = match $entry {
            {local: $url} => (
                if not ($url | isAbsoluteLocalPath) {
                    $"($url) must be an absolute local path"
                }
            ),
            {https: $url} => ()
            {ssh: $url} => ()
            _ => "unrecognized source type (valid types are {local = <path>}, {https = <path>}, {ssh = <path>})"
        };
        if ($errormsg | is-not-empty) {
            {entry: $entry, errormsg: $errormsg}
        }
    }
    | if ($in | is-not-empty) {
        error make $"invalid entries in sync.datapacks.sources:\n($in)"
    };
    $config.sync.worlds.dirs
    | where {
        not ($in | isAbsoluteLocalPath) 
    }
    | if ($in | is-not-empty) {
        error make $"entries in sync.worlds.dirs are not absolute paths:\n ($in)"
    }
    $config.sync.worlds.singles
    | where {
        not ($in | isAbsoluteLocalPath) 
    }
    | if ($in | is-not-empty) {
        error make $"entries in sync.worlds.singles are not absolute paths:\n ($in)"
    }
    $config
}

export def getConfig []: nothing -> Config {
    # create config file if doesn't exist:
    if ($CONFIG_FILE | path type) != 'file' {
        rm -rpf $CONFIG_FILE;
        $DEFAULT_CONFIG
        | to toml
        | saveConfig;
    }
    open $CONFIG_FILE | validateConfig
}

export def saveConfig []: Config -> nothing {
    save -f $CONFIG_FILE
}

export def resolveSource [config: Config]: DatapackReference -> oneof<nothing, ResolvedDatapackSource> {
    let ref = $in;
    def resolveUrl []: string -> string {
        $in | str replace --all $config.meta.wildcard $ref.name
    };
    def checkGitRemote []: string -> oneof<nothing, record<name: string, url: string, branch: string>> {
        let url = $in | resolveUrl;
        let branch = $ref.branch | default $config.sync.datapacks.default_branch;
        let code = ^git ls-remote --exit-code $url $"refs/heads/($branch)"
        | complete
        | get exit_code;
        if ($code == 0) {
            { name: $ref.name, url: $url, branch: $branch }
        }
    };
    for $source in $config.sync.datapacks.sources {
        let found = match $source {
            {local: $path} => (try {
                let path = $path | resolveUrl;
                cd $path;
                let branch = $ref.branch
                | if ($in == null) {
                    if ($config.sync.datapacks.use_local_branch) {
                        ^git branch --show-current
                    } else {
                        let branch = $config.sync.datapacks.default_branch;
                        if (^git status -s -b $branch | complete | get exit_code) != 0 { continue; }
                    }
                } else { $in };
                {
                    name: $ref.name,
                    url: $path,
                    branch: $branch,
                }
            }),
            # with-envs are to prevent prompts
            {https: $url} => (try {
                with-env {
                    GIT_TERMINAL_PROMPT: 0,
                } {
                    $url
                    | checkGitRemote
                }
            }),
            {ssh: $url} => (
                with-env {
                    GIT_TERMINAL_PROMPT: 0,
                    GIT_SSH_COMMAND: "ssh -o BatchMode=yes"
                } {
                    $url
                    | checkGitRemote
                }
            ),
            _ => (error make $"invalid source ($source)"),
        };
        if ($found != null) { return $found };
    }
}

export def readSyncFileHere [config: Config]: nothing -> list<DatapackReference> {
    let syncFilePath = (pwd | syncPath $config);
    if ($syncFilePath | path type) != 'file' { return [] };
    open $syncFilePath
    | lines
    | each {
        parseSyncLine $config
    }
    | uniq-by -l name
}

export def installDatapackHere [
    config: Config,
    forceFresh: bool,
]: ResolvedDatapackSource -> nothing {
    let source = $in;
    cd datapacks;
    if $forceFresh or (not ($source | tryPullInstallHere $config)) {
        $source | cloneInstallHere $config;
    }
}

export def syncPath [config: Config]: string -> string {
    [$in, 'datapacks', $config.sync.file.filename] | path join
}

export def retrieveSyncWorlds [config: Config]: nothing -> list<string> {
    $config.sync?.worlds?.dirs?
    | default []
    | each {
        ls -f $in
        | get name
        | where { ($in | syncPath $config | path type) == 'file' }
    }
    | flatten
    | append (
        $config.sync?.worlds?.singles?
        | default []
        | where { ($in | syncPath $config | path type) == 'file' }
    )
}

export def getWorkingWorld [
    --print-error (-p),
]: nothing -> oneof<nothing, string> {
    $env | get -o $ENV_SYNC_WORLD
    | if ($in | is-empty) and ($print_error) {
        print -e $"(ansi red)no working world set \(($ENV_SYNC_WORLD) environment variable)(ansi reset)";
    } else {$in}
}

export def editSyncFileHere [
    config: Config,
    add: list<DatapackReference>,
    remove: list<string>,
]: nothing -> nothing {
    readSyncFileHere $config
    | append $add
    | uniq-by -l name
    | where { $in.name not-in $remove }
    | each { serializeReference $config }
    | str join (char newline)
    | save -f (pwd | syncPath $config)
}