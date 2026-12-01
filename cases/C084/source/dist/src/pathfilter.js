export class PathFilter {
    ignoredPatterns;
    allowedExtensions;
    constructor(config) {
        this.ignoredPatterns = [
            '.obsidian',
            '.obsidian/**',
            '.git',
            '.git/**',
            'node_modules',
            'node_modules/**',
            '.DS_Store',
            'Thumbs.db',
            ...config?.ignoredPatterns || []
        ];
        this.allowedExtensions = [
            '.md',
            '.markdown',
            '.txt',
            '.base', // Obsidian Bases (YAML)
            '.canvas', // Obsidian Canvas (JSON)
            ...config?.allowedExtensions || []
        ];
    }
    simpleGlobMatch(pattern, path) {

        const normalizedPattern = pattern.replace(/\\/g, '/');

        let regexPattern = normalizedPattern
            .replace(/[\\^$.*+?()[\]{}|]/g, '\\$&') // Escape all regex special chars
            .replace(/\\\*\\\*/g, '.*') // ** matches any number of directories (unescape)
            .replace(/\\\*/g, '[^/]*') // * matches anything except / (unescape)
            .replace(/\\\?/g, '[^/]'); // ? matches single character except / (unescape)

        regexPattern = '^' + regexPattern + '$';
        const regex = new RegExp(regexPattern);
        return regex.test(path);
    }
    isAllowed(path) {
        if (typeof path !== "string") {
            throw new Error("path is required and must be a string");
        }

        const normalizedPath = path.replace(/\\/g, '/');
        if (this.isIgnoredPath(normalizedPath)) {
            return false;
        }

        if (this.allowedExtensions.length > 0 && this.isFile(normalizedPath)) {
            const hasAllowedExtension = this.allowedExtensions.some(ext => normalizedPath.toLowerCase().endsWith(ext.toLowerCase()));
            if (!hasAllowedExtension) {
                return false;
            }
        }
        return true;
    }
    isAllowedForListing(path) {
        if (typeof path !== "string") {
            throw new Error("path is required and must be a string");
        }

        const normalizedPath = path.replace(/\\/g, '/');

        return !this.isIgnoredPath(normalizedPath);
    }
    isIgnoredPath(normalizedPath) {

        for (const pattern of this.ignoredPatterns) {
            if (this.simpleGlobMatch(pattern, normalizedPath)) {
                return true;
            }
        }
        return false;
    }
    isFile(path) {

        if (path.endsWith('/')) {
            return false;
        }

        const lastSlashIndex = path.lastIndexOf('/');
        const lastComponent = lastSlashIndex === -1 ? path : path.substring(lastSlashIndex + 1);

        const lastDotIndex = lastComponent.lastIndexOf('.');
        if (lastDotIndex === -1 || lastDotIndex === 0) {

            return false;
        }
        const extension = lastComponent.substring(lastDotIndex + 1);

        return extension.length >= 1 && extension.length <= 10 && /^[a-zA-Z0-9]+$/.test(extension);
    }
    filterPaths(paths) {
        return paths.filter(path => this.isAllowed(path));
    }
}
