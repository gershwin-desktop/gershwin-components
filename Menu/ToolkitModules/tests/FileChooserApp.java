// SPDX-License-Identifier: BSD-2-Clause
// Asks for files with JFileChooser the way programs do; tests/smoke.sh compares
// the answers with what tests/mock-file-panel-server.m gives back.
import java.awt.FlowLayout;
import java.awt.Window;
import javax.swing.JDialog;
import java.io.File;
import java.util.Arrays;
import javax.swing.JFileChooser;
import javax.swing.JFrame;
import javax.swing.JLabel;
import javax.swing.SwingUtilities;
import javax.swing.Timer;
import javax.swing.filechooser.FileNameExtensionFilter;

public class FileChooserApp {
  static JFrame frame;
  static int ticks;

  static void show(String name, JFileChooser chooser, int result) {
    File[] files = chooser.getSelectedFiles();
    System.out.println(name + " RESULT " + result + " " + chooser.getSelectedFile() + " FILES "
        + Arrays.toString(files) + " FILTER " + chooser.getFileFilter().getDescription());
  }

  // Without a desktop panel the program shows Swing's dialog, as always.
  static void own() {
    JFileChooser chooser = new JFileChooser();
    Timer close = new Timer(1500, e -> {
      for (Window w : Window.getWindows()) {
        if (w instanceof JDialog && w.isShowing()) {
          System.out.println("OWN DIALOG decorated " + !((JDialog) w).isUndecorated() + " shaped "
              + (w.getShape() != null));
        }
      }
      chooser.cancelSelection();
    });
    close.setRepeats(false);
    close.start();
    show("own", chooser, chooser.showOpenDialog(frame));
    System.exit(0);
  }

  static void dialogs() {
    JFileChooser open = new JFileChooser("/tmp");
    open.setDialogTitle("Open Text");
    FileNameExtensionFilter text = new FileNameExtensionFilter("Text Files", "txt", "text");
    FileNameExtensionFilter images = new FileNameExtensionFilter("Images", "png", ".gif");
    open.addChoosableFileFilter(text);
    open.addChoosableFileFilter(images);
    open.setFileFilter(text);
    show("open", open, open.showOpenDialog(frame));

    JFileChooser multiple = new JFileChooser();
    multiple.setMultiSelectionEnabled(true);
    multiple.setSelectedFile(new File("/etc/hostname"));
    show("multiple", multiple, multiple.showOpenDialog(frame));

    JFileChooser save = new JFileChooser();
    save.setSelectedFile(new File("/tmp/report.txt"));
    show("save", save, save.showSaveDialog(frame));

    JFileChooser folder = new JFileChooser("/usr");
    folder.setFileSelectionMode(JFileChooser.DIRECTORIES_ONLY);
    show("folder", folder, folder.showDialog(frame, "Choose"));

    // A program that refuses the first file keeps its dialog open.
    JFileChooser picky = new JFileChooser() {
      int asked;
      @Override public void approveSelection() {
        System.out.println("APPROVE " + getSelectedFile());
        if (asked++ > 0) {
          super.approveSelection();
        }
      }
    };
    show("picky", picky, picky.showOpenDialog(frame));

    JFileChooser cancelled = new JFileChooser();
    show("cancelled", cancelled, cancelled.showOpenDialog(frame));
    System.out.println("TICKS " + (ticks > 0));
    System.exit(0);
  }

  public static void main(String[] arguments) throws Exception {
    SwingUtilities.invokeAndWait(() -> {
      frame = new JFrame("File Choosers");
      frame.setLayout(new FlowLayout());
      frame.add(new JLabel("File chooser test"));
      frame.setSize(400, 300);
      frame.setVisible(true);
      // the program keeps running its event queue while the panel is open
      new Timer(100, e -> ticks++).start();
    });
    // the module starts looking once the program has a window
    Thread.sleep(arguments.length > 0 ? Integer.parseInt(arguments[0]) : 3000);
    if (arguments.length > 1 && arguments[1].equals("own")) {
      SwingUtilities.invokeLater(FileChooserApp::own);
    } else {
      SwingUtilities.invokeLater(FileChooserApp::dialogs);
    }
  }
}
