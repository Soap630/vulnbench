from component import source, body
import re


def generate(root, platform):
    # Use the real address expressions at all four consumers. Values are integer labels,
    # never native pointers, and the crypto backend is absent from the test process.
    adapter = source(root, "BoringSSL.java")
    methods = []
    for m in re.finditer(
        r"(?:private\s+)?static\s+long\s+\w+\s*\((?:ByteBuf|ByteBuffer)\s+\w+[^)]*\)\s*(?=\{)",
        adapter,
    ):
        methods.append(m[0] + body(adapter[m.start() :], re.escape(m[0])))
    operation = source(root, "BoringSSLCryptoOperation.java")
    nonce = source(root, "BoringSSLAEADContext.java")
    expressions = [
        re.search(r"\b" + n + r"\s*=\s*([^;]+);", text)[1]
        for n, text in [
            ("directAadAddress", operation),
            ("directInAddress", operation),
            ("directOutAddress", operation),
            ("nonceAddress", nonce[nonce.index("long computeNext(") :]),
        ]
    ]

    stub = """
import java.nio.ByteBuffer;
class ByteBuf {
    final int base, start, reader, writer, size;
    final boolean explicit;
    ByteBuf(int base, int start, int reader, int writer, int size, boolean explicit) {
        this.base=base; this.start=start; this.reader=reader; this.writer=writer;
        this.size=size; this.explicit=explicit;
    }
    boolean isDirect(){return true;}
    boolean hasMemoryAddress(){return explicit;}
    long memoryAddress(){return base+start;}
    int readerIndex(){return reader;}
    int writerIndex(){return writer;}
    int capacity(){return size;}
    int readableBytes(){return writer-reader;}
    int writableBytes(){return size-writer;}
    ByteBuffer internalNioBuffer(int offset,int length){
        var b=ByteBuffer.allocateDirect(start+size).position(start+offset).limit(start+offset+length);
        BoringSSL.labels.put(b,(long)base);
        return b;
    }
}
class BoringSSL {
    static final java.util.IdentityHashMap<ByteBuffer,Long> labels=new java.util.IdentityHashMap<>();
    static long memory_address(ByteBuffer buf){return labels.get(buf);}
"""
    stub += "\n".join(methods) + "\n}\n"
    return {
        "Buffers.java": stub
        + "class Buffers { static long[] labels(ByteBuf directAad,ByteBuf directIn,ByteBuf directOut,ByteBuf nonce){ return new long[]{"
        + ",".join(expressions)
        + "};}}"
    }
