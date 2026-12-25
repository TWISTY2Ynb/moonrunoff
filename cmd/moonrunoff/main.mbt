///|
// Node includes the runtime and script; moonrun and native include the program.
#cfg(target="js")
fn first_argument() -> Int32 {
  2
}

///|
#cfg(not(target="js"))
fn first_argument() -> Int32 {
  1
}

///|
fn main {
  let args = @env.args()
  let first = first_argument()
  if args.length() != first + 2 || args[first] != "--request" {
    eprintln("Usage: moon run cmd/moonrunoff -- --request '<JSON object>'")
    @env.exit(2)
  }
  // Invalid input is an ordinary CLI failure, not an uncaught runtime panic.
  let result = @runoff.execute_request(args[first + 1]) catch {
    err => {
      eprintln(@debug.to_string(err))
      @env.exit(2)
    }
  }
  println(result)
}
