package com.wangzan101.mika.foregroundfixture;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.*;

/** Runs in the separate test package. Only synthetic, local controls. */
public class ForegroundFixture extends Activity {
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setPadding(60, 240, 60, 60);
        Button action = new Button(this);
        action.setText("Begin sample");
        action.setOnClickListener(view -> action.setText("Sample ready"));
        column.addView(action);
        EditText edit = new EditText(this);
        edit.setHint("Sample field");
        edit.setSingleLine(true);
        column.addView(edit);
        ScrollView scroll = new ScrollView(this);
        LinearLayout list = new LinearLayout(this);
        list.setOrientation(LinearLayout.VERTICAL);
        for (int i = 0; i < 80; i++) {
            TextView text = new TextView(this);
            text.setText("Example row " + i);
            text.setTextSize(20);
            text.setPadding(0, 36, 0, 36);
            list.addView(text);
        }
        scroll.addView(list);
        column.addView(scroll, ViewGroup.LayoutParams.MATCH_PARENT, 800);
        setContentView(column);
    }
}
