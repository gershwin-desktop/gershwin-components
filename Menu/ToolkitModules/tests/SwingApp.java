/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

import java.awt.event.*;
import javax.swing.*;
import javax.swing.event.*;

/* A Swing program with what real ones do to their menus.  Written for Java 8,
   so that every Java there is can run it.  Arguments: seconds to run, look and
   feel class or "-", "decorated" to let Swing draw the title bar. */
public class SwingApp {
    static JFrame frame;
    static JMenuBar bar;
    static int fills, nestedFills, open;

    static void say(String text) {
        System.out.println(text);
        System.out.flush();
    }

    static JMenuItem item(JMenuItem item, String keys) {
        if (keys != null) {
            item.setAccelerator(KeyStroke.getKeyStroke(keys));
        }
        item.addActionListener(e -> say("RUN " + item.getText() + " " + item.isSelected() + " HEIGHT " + bar.getHeight()
            + " QUEUE " + SwingUtilities.isEventDispatchThread()));
        return item;
    }

    static JMenu menu(String title, JMenuItem... items) {
        JMenu menu = new JMenu(title);
        for (JMenuItem item : items) {
            if (item == null) {
                menu.addSeparator();
            } else {
                menu.add(item);
            }
        }
        bar.add(menu);
        return menu;
    }

    static JMenu recent() {
        JMenu recent = new JMenu("Recent");
        JMenu nested = new JMenu("Older");
        /* filled when it opens, emptied when it closes */
        recent.addMenuListener(new MenuListener() {
            public void menuSelected(MenuEvent e) {
                open++;
                fills++;
                recent.add(item(new JMenuItem("Recent " + fills), null));
                recent.add(nested);
            }
            public void menuDeselected(MenuEvent e) {
                open--;
                recent.removeAll();
            }
            public void menuCanceled(MenuEvent e) {
            }
        });
        /* the same with the listener of the popup, and not emptied */
        nested.getPopupMenu().addPopupMenuListener(new PopupMenuListener() {
            public void popupMenuWillBecomeVisible(PopupMenuEvent e) {
                open++;
                nestedFills++;
                nested.removeAll();
                nested.add(item(new JMenuItem("Older " + nestedFills), null));
            }
            public void popupMenuWillBecomeInvisible(PopupMenuEvent e) {
                open--;
            }
            public void popupMenuCanceled(PopupMenuEvent e) {
            }
        });
        return recent;
    }

    static void build() {
        JMenuItem save = item(new JMenuItem("Save"), "ctrl S");
        JCheckBoxMenuItem wrap = new JCheckBoxMenuItem("Wrap", true);
        JCheckBoxMenuItem changed = new JCheckBoxMenuItem("Changed");
        JRadioButtonMenuItem small = new JRadioButtonMenuItem("Small", true);
        JRadioButtonMenuItem large = new JRadioButtonMenuItem("Large");
        JMenuItem dialog = new JMenuItem("Dialog");
        JMenuItem window = new JMenuItem("New Window");
        JMenuItem fail = new JMenuItem("Fail");
        JMenuItem close = item(new JMenuItem("Close"), "ctrl W");
        JMenuItem extra = item(new JMenuItem("Extra"), null);
        ButtonGroup sizes = new ButtonGroup();
        sizes.add(small);
        sizes.add(large);

        frame = new JFrame("swing test");
        bar = new JMenuBar();
        save.setEnabled(false);
        extra.setVisible(false);
        changed.addActionListener(e -> {
            save.setEnabled(changed.isSelected());
            extra.setVisible(changed.isSelected());
        });
        dialog.addActionListener(e -> {
            JOptionPane.showMessageDialog(frame, "A modal dialog");
            say("DIALOG CLOSED");
        });
        window.addActionListener(e -> {
            JFrame other = new JFrame("second window");
            JMenuBar second = new JMenuBar();
            JMenu menu = new JMenu("Second");
            menu.add(item(new JMenuItem("Only Here"), null));
            second.add(menu);
            other.setJMenuBar(second);
            other.setSize(300, 200);
            other.setVisible(true);
        });
        fail.addActionListener(e -> {
            throw new IllegalStateException("on purpose");
        });
        close.addActionListener(e -> frame.dispose());

        JMenu file = menu("File", item(new JMenuItem("Open\u2026"), "ctrl O"), save, extra, null);
        file.add(recent());
        file.add(close);
        menu("Edit", item(new JMenuItem("Options"), "alt O"), item(new JMenuItem("Reload"), "F5"),
             item(new JMenuItem("Previous"), "shift F3"), item(new JMenuItem("Delete"), "DELETE"),
             item(new JMenuItem("Top"), "ctrl HOME"));
        menu("View", item(wrap, "ctrl L"), item(changed, null), null, item(small, null), item(large, null));
        menu("Extras", dialog, window, fail, item(new JMenuItem("<html><b>Bold</b> &amp; plain"), null));

        frame.setJMenuBar(bar);
        frame.add(new JScrollPane(new JTextArea("text")));
        frame.setSize(420, 260);
        frame.setDefaultCloseOperation(JFrame.DISPOSE_ON_CLOSE);
        frame.setVisible(true);
        say("NATURAL HEIGHT " + (bar.getHeight() > 0));
    }

    public static void main(String[] arguments) throws Exception {
        int seconds = Integer.parseInt(arguments[0]);
        Thread.setDefaultUncaughtExceptionHandler((thread, e) -> say("CAUGHT " + e.getMessage()));
        if (arguments.length > 1 && !arguments[1].equals("-")) {
            UIManager.setLookAndFeel(arguments[1]);
        }
        JFrame.setDefaultLookAndFeelDecorated(arguments.length > 2);
        SwingUtilities.invokeAndWait(SwingApp::build);
        Timer end = new Timer(seconds * 1000, e -> {
            say("PAIRS OPEN " + open + " FILLS " + (fills > 0));
            say("END HEIGHT " + bar.getHeight());
            System.exit(0);
        });
        end.start();
    }
}
