--!strict
export type Destination = { type: string, path: string }
export type Entry = {
    name: string,
    relativePath: string,
    isFile: boolean,
    isDirectory: boolean,
    size: number,
}

export type Provider = {
    read status: (destination: Destination) -> (string, string?),
    read test: (destination: Destination) -> (),
    mkdir: (destination: Destination, relativePath: string) -> (),
    upload: (destination: Destination, relativePath: string, sourcePath: string) -> (),
    download: (destination: Destination, relativePath: string, outputPath: string) -> (),
    exists: (destination: Destination, relativePath: string) -> boolean,
    list: (destination: Destination, relativePath: string) -> {Entry},
    remove: (destination: Destination, relativePath: string, recursive: boolean?) -> (),
    write: (destination: Destination, relativePath: string, contents: string) -> (),
    read: (destination: Destination, relativePath: string) -> string,
}

return {}
