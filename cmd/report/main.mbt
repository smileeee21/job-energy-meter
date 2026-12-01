///|
extern "js" fn input_text() -> String =
  #| () => {
  #|   const input = globalThis.energyInput;
  #|   return JSON.stringify({ readings: input.readings, jobs: input.jobs,
  #|     rate: input.tariffFenPerKwh, gap: input.maxGapMinutes });
  #| }

///|
fn main {
  let raw = try! @json.parse(input_text())
  let input : Input = try! @json.from_json(raw)
  println(@json.ToJson::to_json(account(input)).stringify())
}
