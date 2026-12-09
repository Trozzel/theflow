import 'package:hooks/hooks.dart';
import 'package:native_toolchain_rust/native_toolchain_rust.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    await RustBuilder(
      cratePath: '..',
      assetName: 'inbox_store.dart',
      extraCargoBuildArgs: ['--lib', '--locked'],
    ).run(input: input, output: output);
  });
}
