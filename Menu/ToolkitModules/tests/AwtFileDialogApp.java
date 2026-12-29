// SPDX-License-Identifier: BSD-2-Clause
// AWT's FileDialog, which the JVM runs as a GTK 3 dialog of a GTK it opens
// with RTLD_LOCAL.  Arguments: folder, open or save.  Prints what it got.
import java.awt.FileDialog;
import java.awt.Frame;

public class AwtFileDialogApp {
  public static void main(String[] args) {
    boolean save = args.length > 1 && args[1].equals("save");
    Frame frame = new Frame("AWT host");
    frame.setSize(200, 100);
    frame.setVisible(true);
    FileDialog dialog =
        new FileDialog(frame, save ? "AWT Save" : "AWT Open", save ? FileDialog.SAVE : FileDialog.LOAD);
    dialog.setDirectory(args[0]);
    if (save) {
      dialog.setFile("Untitled.txt");
    }
    dialog.setVisible(true);
    System.out.println("FILE " + dialog.getDirectory() + dialog.getFile());
    System.out.println("DONE");
    System.exit(0);
  }
}
