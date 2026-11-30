public class Try {
    public static void main(String[] args) {
        var buf = new ByteBuf(500, 0, 0, 3, 8, true);
        System.out.println(java.util.Arrays.toString(Buffers.labels(buf, buf, buf, buf)));
    }
}
