using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Windows.Forms;

// This alias prevents an "ambiguous reference" error with System.Windows.Forms.VisualStyles
using Button = System.Windows.Forms.Button;

namespace SolemateKicks
{
    /// <summary>
    /// Colors, fonts and styling helpers taken from the Solemate logo (red / white / black).
    /// The palette is unchanged. This version only refines the details: softer rounded buttons, airier tables,
    /// cleaner inputs and tabs, and one place (Polish) that applies the same finish to every screen and dialog.
    /// </summary>
    public static class Theme
    {
        // ---- Palette (unchanged) ----
        public static readonly Color Red = Color.FromArgb(230, 0, 0);        // logo red  #E60000
        public static readonly Color RedDark = Color.FromArgb(176, 0, 0);    // hover / shadow
        public static readonly Color RedSoft = Color.FromArgb(253, 232, 232);// light tint for selection / highlight
        public static readonly Color White = Color.White;
        public static readonly Color Ink = Color.FromArgb(24, 24, 24);       // near-black text
        public static readonly Color Canvas = Color.FromArgb(244, 244, 244); // page background
        public static readonly Color Line = Color.FromArgb(222, 222, 222);
        public static readonly Color Muted = Color.FromArgb(110, 110, 110);
        public static readonly Color Ok = Color.FromArgb(22, 128, 60);       // status: approved / in stock
        public static readonly Color Warn = Color.FromArgb(196, 116, 0);     // status: pending / low stock

        // softer lines used inside tables and cards (same grey family as Line)
        private static readonly Color LineSoft = Color.FromArgb(235, 235, 235);
        private static readonly Color RowAlt = Color.FromArgb(250, 250, 250);

        // ---- Fonts (semibold for labels and buttons; bold italic still echoes the logo lettering) ----
        public static readonly Font FontBody = new Font("Segoe UI", 10f);
        public static readonly Font FontBold = new Font("Segoe UI Semibold", 10f);
        public static readonly Font FontButton = new Font("Segoe UI Semibold", 9.5f);
        public static readonly Font FontSmall = new Font("Segoe UI", 9f);
        public static readonly Font FontSection = new Font("Segoe UI", 11.5f, FontStyle.Bold | FontStyle.Italic);
        public static readonly Font FontHeading = new Font("Segoe UI", 20f, FontStyle.Bold | FontStyle.Italic);

        public static Color StatusColor(string status)
        {
            switch (status)
            {
                case Statuses.Approved: return Ok;
                case Statuses.Pending: return Warn;
                case Statuses.Rejected: return Red;
                default: return Muted;
            }
        }

        // ==================================================================
        //  Buttons: rounded, anti-aliased, same red / white colors
        // ==================================================================
        private enum BtnKind { Primary, Secondary, OnRed }

        private sealed class BtnState
        {
            public BtnKind Kind;
            public bool Hover;
            public bool Down;
            public bool Hooked;
        }

        private static readonly ConditionalWeakTable<Button, BtnState> BtnStates = new ConditionalWeakTable<Button, BtnState>();
        private const int ButtonRadius = 6;

        public static Button MakeButton(string text, int width, bool primary, EventHandler onClick)
        {
            Button b = new Button { Text = text, Width = width };
            StyleButton(b, primary);
            if (onClick != null) b.Click += onClick;
            return b;
        }

        /// <summary>primary = solid red, otherwise white with red outline. Disabled buttons turn grey.</summary>
        public static void StyleButton(Button b, bool primary)
        {
            b.Height = 38;
            ApplyButtonStyle(b, primary ? BtnKind.Primary : BtnKind.Secondary);
            WatchForPolish(b);
        }

        /// <summary>White-outlined button for use on the red header bar.</summary>
        public static void StyleButtonOnRed(Button b)
        {
            ApplyButtonStyle(b, BtnKind.OnRed);
            WatchForPolish(b);
        }

        private static void ApplyButtonStyle(Button b, BtnKind kind)
        {
            b.FlatStyle = FlatStyle.Flat;
            b.Cursor = b.Enabled ? Cursors.Hand : Cursors.Default;
            b.Font = FontButton;
            b.UseVisualStyleBackColor = false;
            b.UseMnemonic = false;                 // "REPORTS & ISSUES" shows the & instead of hiding it
            b.FlatAppearance.BorderSize = 0;       // the border is drawn in Paint

            // colors used before the first paint (and as a fallback): the same palette as before
            bool solid = kind != BtnKind.Secondary;
            b.BackColor = solid ? Red : White;
            b.ForeColor = solid ? White : Red;
            b.FlatAppearance.MouseOverBackColor = solid ? RedDark : RedSoft;
            b.FlatAppearance.MouseDownBackColor = solid ? RedDark : RedSoft;

            BtnState st = BtnStates.GetValue(b, k => new BtnState());
            st.Kind = kind;
            if (!st.Hooked)
            {
                st.Hooked = true;
                b.Paint += OnButtonPaint;
                b.MouseEnter += (s, e) => { st.Hover = true; b.Invalidate(); };
                b.MouseLeave += (s, e) => { st.Hover = false; st.Down = false; b.Invalidate(); };
                b.MouseDown += (s, e) => { st.Down = true; b.Invalidate(); };
                b.MouseUp += (s, e) => { st.Down = false; b.Invalidate(); };
                b.EnabledChanged += (s, e) =>
                {
                    b.Cursor = b.Enabled ? Cursors.Hand : Cursors.Default;
                    b.Invalidate();
                };
            }
            b.Invalidate();
        }

        private static void OnButtonPaint(object sender, PaintEventArgs e)
        {
            Button b = (Button)sender;
            BtnState st;
            if (!BtnStates.TryGetValue(b, out st)) return;

            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;

            // the square corners of the base button take the color of whatever is behind it
            g.Clear(b.Parent != null ? b.Parent.BackColor : Canvas);

            bool hot = b.Enabled && (st.Hover || st.Down);
            Color fill, border, text;
            if (!b.Enabled)
            {
                fill = Line; border = Line; text = Muted;
            }
            else if (st.Kind == BtnKind.Primary)
            {
                fill = hot ? RedDark : Red; border = fill; text = White;
            }
            else if (st.Kind == BtnKind.OnRed)
            {
                fill = hot ? RedDark : Red; border = White; text = White;
            }
            else
            {
                fill = hot ? RedSoft : White; border = hot ? RedDark : Red; text = hot ? RedDark : Red;
            }

            Rectangle r = new Rectangle(0, 0, b.Width - 1, b.Height - 1);
            using (GraphicsPath path = RoundedRect(r, ButtonRadius))
            using (SolidBrush br = new SolidBrush(fill))
            using (Pen pen = new Pen(border, 1f))
            {
                g.FillPath(br, path);
                g.DrawPath(pen, path);
            }

            Rectangle textArea = st.Down ? new Rectangle(0, 1, b.Width, b.Height) : new Rectangle(0, 0, b.Width, b.Height);
            TextRenderer.DrawText(g, b.Text, b.Font, textArea, text,
                TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter |
                TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
        }

        private static GraphicsPath RoundedRect(Rectangle r, int radius)
        {
            int d = radius * 2;
            GraphicsPath p = new GraphicsPath();
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        // ==================================================================
        //  Layout pieces
        // ==================================================================
        /// <summary>Red top bar with the logo and a page title.</summary>
        public static Panel MakeHeader(string title, string subtitle)
        {
            Panel p = new Panel { Dock = DockStyle.Fill, BackColor = Red, Margin = new Padding(0) };

            LogoControl logo = new LogoControl { Location = new Point(20, 6), Size = new Size(64, 64) };

            Label lblTitle = new Label
            {
                Text = title.ToUpper(),
                Font = FontHeading,
                ForeColor = White,
                BackColor = Red,
                AutoSize = true,
                Location = new Point(100, 8)
            };

            Label lblSub = new Label
            {
                Text = subtitle,
                Font = FontSmall,
                ForeColor = Color.FromArgb(255, 220, 220),
                BackColor = Red,
                AutoSize = true,
                Location = new Point(104, 48)
            };

            p.Controls.Add(logo);
            p.Controls.Add(lblTitle);
            p.Controls.Add(lblSub);
            WatchForPolish(p);
            return p;
        }

        /// <summary>White "card" panel with a thin border and a little more breathing room.</summary>
        public static Panel MakeCard(Padding padding)
        {
            Panel p = new Panel { BackColor = White, Dock = DockStyle.Fill, Padding = padding, Margin = new Padding(10) };
            p.Paint += (s, e) =>
            {
                using (Pen pen = new Pen(Line))
                    e.Graphics.DrawRectangle(pen, 0, 0, p.Width - 1, p.Height - 1);
                using (Pen soft = new Pen(LineSoft))
                    e.Graphics.DrawLine(soft, 1, p.Height - 2, p.Width - 2, p.Height - 2);
            };
            p.Resize += (s, e) => p.Invalidate();
            WatchForPolish(p);
            return p;
        }

        /// <summary>Section title in red italics with a slim red accent bar on its left.</summary>
        public static Label MakeSectionTitle(string text)
        {
            Label l = new Label
            {
                Text = text.ToUpper(),
                Font = FontSection,
                ForeColor = Red,
                Dock = DockStyle.Top,
                Height = 34,
                AutoSize = false,
                UseMnemonic = false,
                Padding = new Padding(12, 0, 0, 0),
                TextAlign = ContentAlignment.MiddleLeft
            };
            l.Paint += (s, e) =>
            {
                using (SolidBrush br = new SolidBrush(Red))
                    e.Graphics.FillRectangle(br, 0, 8, 4, Math.Max(8, l.Height - 16));
            };
            WatchForPolish(l);
            return l;
        }

        // ==================================================================
        //  Grids: more air, softer lines, same red header
        // ==================================================================
        public static void StyleGrid(DataGridView g)
        {
            g.AutoGenerateColumns = false;
            g.AllowUserToAddRows = false;
            g.AllowUserToDeleteRows = false;
            g.AllowUserToResizeRows = false;
            g.AllowUserToResizeColumns = false;
            g.MultiSelect = false;
            g.RowHeadersVisible = false;
            g.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
            g.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
            g.BackgroundColor = White;
            g.BorderStyle = BorderStyle.None;
            g.CellBorderStyle = DataGridViewCellBorderStyle.SingleHorizontal;
            g.GridColor = LineSoft;
            g.EnableHeadersVisualStyles = false;
            g.ColumnHeadersBorderStyle = DataGridViewHeaderBorderStyle.None;
            g.ColumnHeadersHeightSizeMode = DataGridViewColumnHeadersHeightSizeMode.DisableResizing;
            g.ColumnHeadersHeight = 40;
            g.RowTemplate.Height = 36;
            g.Dock = DockStyle.Fill;

            g.ColumnHeadersDefaultCellStyle.BackColor = Red;
            g.ColumnHeadersDefaultCellStyle.ForeColor = White;
            g.ColumnHeadersDefaultCellStyle.Font = FontBold;
            g.ColumnHeadersDefaultCellStyle.SelectionBackColor = Red;
            g.ColumnHeadersDefaultCellStyle.SelectionForeColor = White;
            g.ColumnHeadersDefaultCellStyle.Alignment = DataGridViewContentAlignment.MiddleLeft;
            g.ColumnHeadersDefaultCellStyle.Padding = new Padding(8, 0, 8, 0);

            g.DefaultCellStyle.Font = FontBody;
            g.DefaultCellStyle.BackColor = White;
            g.DefaultCellStyle.ForeColor = Ink;
            g.DefaultCellStyle.SelectionBackColor = RedSoft;
            g.DefaultCellStyle.SelectionForeColor = Ink;
            g.DefaultCellStyle.Padding = new Padding(8, 0, 8, 0);

            g.AlternatingRowsDefaultCellStyle.BackColor = RowAlt;

            EnableDoubleBuffer(g);   // smoother scrolling
        }

        public static DataGridViewTextBoxColumn AddColumn(DataGridView grid, string name, string header, string dataProperty,
            float fillWeight, string format = null, bool readOnly = true,
            DataGridViewContentAlignment align = DataGridViewContentAlignment.MiddleLeft)
        {
            DataGridViewTextBoxColumn col = new DataGridViewTextBoxColumn
            {
                Name = name,
                HeaderText = header,
                DataPropertyName = dataProperty,
                FillWeight = fillWeight,
                ReadOnly = readOnly,
                SortMode = DataGridViewColumnSortMode.NotSortable
            };
            col.DefaultCellStyle.Alignment = align;
            col.HeaderCell.Style.Alignment = align;
            if (format != null) col.DefaultCellStyle.Format = format;
            grid.Columns.Add(col);
            return col;
        }

        // ==================================================================
        //  Polish: one finishing touch for every screen and dialog
        //  (clean inputs, flat tabs, "&" shown as text, less flicker).
        //  It runs by itself: when a screen opens, and every second for controls added later.
        // ==================================================================
        private static readonly ConditionalWeakTable<Control, object> Polished = new ConditionalWeakTable<Control, object>();
        private static readonly ConditionalWeakTable<Control, object> Watched = new ConditionalWeakTable<Control, object>();
        private static System.Windows.Forms.Timer _polishTimer;

        /// <summary>Called once from Program.Main.</summary>
        public static void StartAutoPolish()
        {
            if (_polishTimer != null) return;
            _polishTimer = new System.Windows.Forms.Timer { Interval = 1000 };
            _polishTimer.Tick += (s, e) =>
            {
                try
                {
                    List<Form> open = new List<Form>();
                    foreach (Form f in Application.OpenForms) open.Add(f);
                    foreach (Form f in open) Polish(f);
                }
                catch (Exception) { /* styling must never stop the program */ }
            };
            _polishTimer.Start();
        }

        /// <summary>When this control gets its window, polish the whole form it is on (before it is first drawn).</summary>
        private static void WatchForPolish(Control c)
        {
            object mark;
            if (Watched.TryGetValue(c, out mark)) return;
            Watched.Add(c, null);
            c.HandleCreated += (s, e) =>
            {
                try
                {
                    // wait until the window has finished being created, but run before it is first drawn
                    c.BeginInvoke(new Action(() =>
                    {
                        try
                        {
                            Form f = c.FindForm();
                            Polish(f != null ? (Control)f : c);
                        }
                        catch (Exception) { }
                    }));
                }
                catch (Exception) { }
            };
        }

        public static void Polish(Control root)
        {
            if (root == null) return;
            PolishOne(root);
            Control[] kids = new Control[root.Controls.Count];
            root.Controls.CopyTo(kids, 0);
            foreach (Control c in kids) Polish(c);
        }

        private static void PolishOne(Control c)
        {
            object mark;
            if (Polished.TryGetValue(c, out mark)) return;
            Polished.Add(c, null);

            try
            {
                TextBox tb = c as TextBox;
                if (tb != null)
                {
                    if (tb.BorderStyle == BorderStyle.Fixed3D) tb.BorderStyle = BorderStyle.FixedSingle;
                    return;
                }

                ComboBox cb = c as ComboBox;
                if (cb != null)
                {
                    cb.FlatStyle = FlatStyle.Flat;
                    cb.BackColor = White;
                    return;
                }

                NumericUpDown nud = c as NumericUpDown;
                if (nud != null)
                {
                    nud.BorderStyle = BorderStyle.FixedSingle;
                    return;
                }

                Label lbl = c as Label;
                if (lbl != null)
                {
                    lbl.UseMnemonic = false;
                    return;
                }

                Button btn = c as Button;
                if (btn != null)
                {
                    btn.UseMnemonic = false;
                    return;
                }

                TabControl tabs = c as TabControl;
                if (tabs != null)
                {
                    if (!tabs.IsHandleCreated) StyleTabs(tabs);
                    return;
                }

                if (c is DataGridView || c is Panel || c is TableLayoutPanel || c is FlowLayoutPanel || c is Form)
                    EnableDoubleBuffer(c);
            }
            catch (Exception) { }
        }

        private static readonly ConditionalWeakTable<TabControl, object> TabsStyled = new ConditionalWeakTable<TabControl, object>();

        /// <summary>Flat tabs: white selected tab with a red top line, muted text for the others. Call it right after creating the TabControl.</summary>
        public static void StyleTabs(TabControl t)
        {
            object mark;
            if (TabsStyled.TryGetValue(t, out mark)) return;
            TabsStyled.Add(t, null);

            t.DrawMode = TabDrawMode.OwnerDrawFixed;
            t.Padding = new Point(22, 8);
            t.DrawItem += (s, e) =>
            {
                TabControl tc = (TabControl)s;
                if (e.Index < 0 || e.Index >= tc.TabPages.Count) return;

                Rectangle r = tc.GetTabRect(e.Index);
                bool selected = e.Index == tc.SelectedIndex;

                using (SolidBrush bg = new SolidBrush(selected ? White : Canvas))
                    e.Graphics.FillRectangle(bg, r);

                if (selected)
                {
                    using (SolidBrush bar = new SolidBrush(Red))
                        e.Graphics.FillRectangle(bar, r.X, r.Y, r.Width, 3);
                }

                TextRenderer.DrawText(e.Graphics, tc.TabPages[e.Index].Text, tc.Font, r,
                    selected ? Red : Muted,
                    TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter |
                    TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
            };
            t.SelectedIndexChanged += (s, e) => t.Invalidate();
            t.Invalidate();
        }

        private static void EnableDoubleBuffer(Control c)
        {
            try
            {
                PropertyInfo pi = typeof(Control).GetProperty("DoubleBuffered", BindingFlags.Instance | BindingFlags.NonPublic);
                if (pi != null) pi.SetValue(c, true, null);
            }
            catch (Exception) { }
        }
    }

    /// <summary>
    /// The Solemate logo drawn with GDI+: red ring, white disc, bold italic black "Sole / mate"
    /// and the small (PH) badge. No image file needed - it scales to any square size.
    /// </summary>
    public class LogoControl : Control
    {
        public LogoControl()
        {
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint |
                     ControlStyles.OptimizedDoubleBuffer | ControlStyles.ResizeRedraw, true);
            Size = new Size(64, 64);
            BackColor = Theme.Red;
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.AntiAliasGridFit;
            g.Clear(Theme.Red);

            float d = Math.Min(Width, Height) - 3f;
            float ox = (Width - d) / 2f;
            float oy = (Height - d) / 2f;

            // red ring (outlined in white so it shows on the red header) + white disc
            using (SolidBrush red = new SolidBrush(Theme.Red))
                g.FillEllipse(red, ox, oy, d, d);
            using (Pen rim = new Pen(Color.White, Math.Max(1.5f, d * 0.02f)))
                g.DrawEllipse(rim, ox, oy, d, d);

            float ring = d * 0.10f;
            RectangleF disc = new RectangleF(ox + ring, oy + ring, d - 2f * ring, d - 2f * ring);
            g.FillEllipse(Brushes.White, disc);

            // ---- "Sole" over "mate" (bold italic, black) ----
            StringFormat fmt = StringFormat.GenericTypographic;
            float maxWidth = disc.Width * 0.80f;
            float refPx = 100f;
            float wSole, wMate;
            using (Font refFont = new Font("Segoe UI", refPx, FontStyle.Bold | FontStyle.Italic, GraphicsUnit.Pixel))
            {
                wSole = g.MeasureString("Sole", refFont, PointF.Empty, fmt).Width;
                wMate = g.MeasureString("mate", refFont, PointF.Empty, fmt).Width;
            }

            float px = Math.Min(refPx * maxWidth / Math.Max(wSole, wMate), disc.Height * 0.42f);
            using (Font f = new Font("Segoe UI", px, FontStyle.Bold | FontStyle.Italic, GraphicsUnit.Pixel))
            using (SolidBrush ink = new SolidBrush(Theme.Ink))
            {
                SizeF s1 = g.MeasureString("Sole", f, PointF.Empty, fmt);
                SizeF s2 = g.MeasureString("mate", f, PointF.Empty, fmt);

                float lineH = s1.Height * 0.80f;
                float top = disc.Y + (disc.Height - lineH * 2f) / 2f - lineH * 0.05f;
                float x1 = disc.X + (disc.Width - Math.Max(s1.Width, s2.Width)) / 2f;
                float x2 = disc.X + (disc.Width - s2.Width) / 2f + px * 0.04f;

                g.DrawString("Sole", f, ink, x1, top, fmt);
                g.DrawString("mate", f, ink, x2, top + lineH, fmt);

                // ---- small (PH) badge, only when the logo is big enough to read it ----
                if (d >= 120f)
                {
                    float bd = d * 0.085f;
                    float bx = x1 + s1.Width + d * 0.035f;
                    float by = top + s1.Height * 0.30f;
                    using (Pen pen = new Pen(Theme.Ink, 1.2f))
                        g.DrawEllipse(pen, bx, by, bd, bd);
                    using (Font small = new Font("Segoe UI", bd * 0.42f, FontStyle.Regular, GraphicsUnit.Pixel))
                    using (StringFormat center = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
                        g.DrawString("PH", small, ink, new RectangleF(bx, by, bd, bd), center);
                }
            }
        }
    }
}
