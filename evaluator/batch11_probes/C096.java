class Probe {
    public static void main(String[] args) {
        for (boolean compress : new boolean[]{true, false}) {
            for (int[] range : new int[][]{{1,3},{5,0},{3,3},{0,-1},{-1,1},{4,Integer.MAX_VALUE}}) {
                Recorder.record = "untouched";
                try {
                    byte[] data = new byte[5];
                    if (compress) new ZstdDictCompress(data,range[0],range[1],4);
                    else new ZstdDictDecompress(data,range[0],range[1]);
                    ProbeOutput.out.println(Recorder.record);
                } catch (IllegalArgumentException | IndexOutOfBoundsException e) { ProbeOutput.out.println("rejected|" + Recorder.record); }
            }
        }
    }
}
