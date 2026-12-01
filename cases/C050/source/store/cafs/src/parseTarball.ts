    if (fileName.includes('./')) {

      fileName = path.posix.join('/', fileName).slice(1)
    }

      files.set(fileName.replaceAll('//', '/'), { offset: blockStart + 512, mode, size: fileSize })
