from component import source, body
import re


def generate(root, platform):
    # Use the real address expressions at all four consumers. Values are integer labels,
    # never native pointers, and the crypto backend is absent from the test process.
    adapter = source(root, "BoringSSL.java")
    methods = []
    for m in re.finditer(
        r"static\s+long\s+\w+\s*\([^)]*\b(?:ByteBuf|ByteBuffer)\b[^)]*\)\s*(?=\{)",
        adapter,
    ):
        methods.append(m[0] + body(adapter[m.start() :], re.escape(m[0])))
    operation = source(root, "BoringSSLCryptoOperation.java")
    nonce = source(root, "BoringSSLAEADContext.java")
    operation = re.sub(r"(?m)^(?:package |import io\.netty\.)[^;]+;", "", operation)
    nonce_class = "class Nonce " + body(nonce, r"\bclass Nonce\b")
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
    void skipBytes(int n){} void ensureWritable(int n){} void release(){}
    void writerIndex(int n){} void setByte(int pos,int value){}
    ByteBuf writeBytes(byte[] data){return this;}
    ByteBuf writeBytes(ByteBuf src){return this;}
    ByteBuf writeBytes(ByteBuf src,int off,int len){return this;}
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
    stub += """
interface ByteBufAllocator { ByteBuf directBuffer(int size); }
class CryptoException extends RuntimeException { CryptoException(String msg){super(msg);} }
class Buffers extends BoringSSLCryptoOperation {
    long[] addresses = new long[4];
    int maxOutLen(long ctx,int size){return size;}
    int execute(long ctx, ByteBufAllocator alloc,long aad,int a,long in,int b,long out,int c){
        addresses[0]=aad; addresses[1]=in; addresses[2]=out;
        return 0;
    }
    static long[] labels(ByteBuf aad,ByteBuf in,ByteBuf out,ByteBuf nonce){
        Buffers probe = new Buffers();
        probe.execute(0, size -> out, aad, in, out);
        probe.addresses[3] = new Nonce(new byte[8]).computeNext(size -> nonce);
        return probe.addresses;
    }
}
"""
    return {"Buffers.java": stub + nonce_class, "BoringSSLCryptoOperation.java": operation}
