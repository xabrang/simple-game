const std = @import("std");
const sokol = @import("sokol");
const sg = sokol.gfx;
const sapp = sokol.app;
const sglue = sokol.glue;
const slog = sokol.log;
const shd = @import("shader");
const math = std.math;

const Mat4 = [16]f32;

fn mat4Identity() Mat4 {
    return .{
        1, 0, 0, 0,
        0, 1, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
    };
}

// Column-major multiplication: result = a * b
fn mat4Mul(a: Mat4, b: Mat4) Mat4 {
    var r: Mat4 = undefined;
    // r[col*4 + row] = sum_k a[k*4 + row] * b[col*4 + k]
    var col: usize = 0;
    while (col < 4) : (col += 1) {
        var row: usize = 0;
        while (row < 4) : (row += 1) {
            var sum: f32 = 0.0;
            var k: usize = 0;
            while (k < 4) : (k += 1) {
                sum += a[k * 4 + row] * b[col * 4 + k];
            }
            r[col * 4 + row] = sum;
        }
    }
    return r;
}

fn mat4Ortho(l: f32, r: f32, b: f32, t: f32, n: f32, f: f32) Mat4 {
    var m = mat4Identity();
    m[0] = 2.0 / (r - l);
    m[5] = 2.0 / (t - b);
    m[10] = -2.0 / (f - n);
    m[12] = -(r + l) / (r - l);
    m[13] = -(t + b) / (t - b);
    m[14] = -(f + n) / (f - n);
    return m;
}

fn mat4RotateY(angle: f32) Mat4 {
    const c = math.cos(angle);
    const s = math.sin(angle);
    // column-major
    return .{
        c, 0, -s, 0,
        0, 1, 0,  0,
        s, 0, c,  0,
        0, 0, 0,  1,
    };
}

fn mat4RotateX(angle: f32) Mat4 {
    const c = math.cos(angle);
    const s = math.sin(angle);
    // column-major
    return .{
        1, 0,  0, 0,
        0, c,  s, 0,
        0, -s, c, 0,
        0, 0,  0, 1,
    };
}

fn degToRad(d: f32) f32 {
    return d * (math.pi / 180.0);
}

// ---------- App state ----------
const State = struct {
    pass_action: sg.PassAction = .{},
    pip: sg.Pipeline = .{},
    bind: sg.Bindings = .{},
    zoom: f32 = 1.0,
    scroll_y: f32 = 0.0,
    pan_x: f32 = 0.0,
    pan_y: f32 = 0.0,
    rot_y: f32 = math.pi / 4.0,
};

var state: State = .{};

const vertices = [_]f32{
    // tri 1
    0.35, 0.05, 0.30, 0.8, 0.6, 0.3, 1.0,
    0.75, 0.05, 0.30, 0.8, 0.6, 0.3, 1.0,
    0.75, 0.45, 0.30, 0.8, 0.6, 0.3, 1.0,
    // tri 2
    0.35, 0.05, 0.30, 0.8, 0.6, 0.3, 1.0,
    0.75, 0.45, 0.30, 0.8, 0.6, 0.3, 1.0,
    0.35, 0.45, 0.30, 0.8, 0.6, 0.3, 1.0,
};

export fn init() void {
    sg.setup(.{
        .environment = sglue.environment(),
        .logger = .{ .func = slog.func },
    });

    state.pass_action.colors[0] = .{
        .load_action = .CLEAR,
        .clear_value = .{ .r = 0.7, .g = 0.7, .b = 0.7, .a = 1.0 },
    };

    state.bind.vertex_buffers[0] = sg.makeBuffer(.{
        .data = sg.asRange(&vertices),
    });

    const shader = sg.makeShader(shd.triangleShaderDesc(sg.queryBackend()));

    var pip_desc: sg.PipelineDesc = .{
        .shader = shader,
    };

    pip_desc.layout.buffers[0].stride = @sizeOf(f32) * 7;
    pip_desc.layout.attrs[0].format = .FLOAT3; // position
    pip_desc.layout.attrs[1].format = .FLOAT4; // color

    state.pip = sg.makePipeline(pip_desc);
}

export fn frame() void {
    // apply scroll (zoom)
    const dz_from_scroll = state.scroll_y * 0.1;
    state.zoom += dz_from_scroll;
    state.scroll_y = 0.0;
    state.zoom = math.clamp(state.zoom, 0.1, 5.0);

    const aspect = sapp.widthf() / sapp.heightf();
    const view_size = 1.0 / state.zoom;

    const proj = mat4Ortho(-view_size * aspect + state.pan_x, view_size * aspect + state.pan_x, -view_size + state.pan_y, view_size + state.pan_y, -10.0, 10.0);

    const angleY = state.rot_y;
    const angleX = degToRad(35.2643897);
    const rotY = mat4RotateY(angleY);
    const rotX = mat4RotateX(angleX);
    const view = mat4Mul(rotX, rotY);
    const mvp = mat4Mul(proj, view);

    sg.beginPass(.{ .action = state.pass_action, .swapchain = sglue.swapchain() });
    sg.applyViewport(0, 0, sapp.width(), sapp.height(), true);
    sg.applyPipeline(state.pip);
    sg.applyBindings(state.bind);

    sg.applyUniforms(0, sg.asRange(&mvp));

    sg.draw(0, 6, 1);

    sg.endPass();
    sg.commit();
}

export fn input_cb(ev: [*c]const sapp.Event) callconv(.c) void {
    const e = ev.*;
    switch (e.type) {
        .MOUSE_SCROLL => {
            state.scroll_y += e.scroll_y;
        },
        .KEY_DOWN => {
            const rot_step: f32 = degToRad(2.5);
            switch (e.key_code) {
                .Q => state.rot_y -= rot_step,
                .E => state.rot_y += rot_step,
                .A => state.pan_x -= 0.02,
                .D => state.pan_x += 0.02,
                .W => state.pan_y += 0.02,
                .S => state.pan_y -= 0.02,
                else => {},
            }
        },
        else => {},
    }
}

export fn cleanup() void {
    sg.shutdown();
}

pub fn main() void {
    sapp.run(.{
        .init_cb = init,
        .frame_cb = frame,
        .event_cb = input_cb,
        .cleanup_cb = cleanup,
        .width = 800,
        .height = 600,
        .gl_major_version = 3,
        .gl_minor_version = 3,
        .sample_count = 4,
        .window_title = "Simple Game",
        .logger = .{ .func = slog.func },
        .win32_console_attach = true,
    });
}
