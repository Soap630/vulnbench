class Probe {
    public static void main(String[] args) {
        for (boolean compress : new boolean[]{true, false}) {
            for (int[] range : new int[][]{{1,3},{5,0},{3,3},{0,-1}}) {
                Recorder.record = "untouched";
                try {
                    byte[] data = new byte[5];
                    if (compress) new ZstdDictCompress(data,range[0],range[1],4);
                    else new ZstdDictDecompress(data,range[0],range[1]);
                    System.out.println(Recorder.record);
                } catch (IllegalArgumentException e) { System.out.println("rejected|" + Recorder.record); }
            }
        }
    }
}
