package net.jpountz.xxhash;
public class Try {
    public static void main(String[] args) {
        var stream = new StreamingXXHash32JNI(1);
        stream.update(new byte[8], 1, 3);
        System.out.println("updates=" + XXHashJNI.calls);
    }
}
