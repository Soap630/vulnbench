    public ZstdDictDecompress(byte @NotNull [] dict, int offset, int length) {
        if (offset < 0 || length < 0 || offset > dict.length - length) {
            throw new IllegalArgumentException("Invalid offset/length for dictionary buffer");
        }

        init(dict, offset, length);

        if (nativePtr == 0L) {
           throw new IllegalStateException("ZSTD_createDDict failed");
        }

        storeFence();
    }
