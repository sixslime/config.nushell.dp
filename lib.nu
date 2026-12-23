
const LOCAL_DIR = (path self ./.local);

const DEFAULT_SYNCFILE_NAME = '.dpsync';
const CONFIG_FILE = [$LOCAL_DIR, 'config.toml'] | path join;

# config types:
export type ConfigMeta = record<wildcard: string>;
export type ConfigSyncFile = record<filename: string, branch_separator: string>;
export type ConfigSync = record<datapack_sources: list<string>, worlds_dirs: list<string>, world_singles: list<string>, file: ConfigSyncFile>;
export type Config = record<meta: ConfigMeta, sync: ConfigSync>;

# other types:
type DatapackReference = string;
type GitSource = record<url: string, branch: oneof<nothing, string>>

const DEFAULT_CONFIG: Config = {
    meta: {
        wildcard: '*',
    },
    sync: {
        datapack_sources: [],
        worlds_dirs: [],
        world_singles: [],
        file: {
            filename: '.dpsync',
            branch_separator: '#',
        },
    },
};

export def getConfig []: nothing -> Config {
    # create config file if doesn't exist:
    if ($CONFIG_FILE | path type) != 'file' {
        rm -rf $CONFIG_FILE;
        $DEFAULT_CONFIG
        | to toml
        | save -f $CONFIG_FILE;
    }
    open $CONFIG_FILE
}

export def saveConfig []: Config -> nothing {
    save -f $CONFIG_FILE
}

export def resolveReference [config: Config]: DatapackReference -> oneof<nothing, GitSource> {

}