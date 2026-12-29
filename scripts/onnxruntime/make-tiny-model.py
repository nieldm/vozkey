"""Writes the tiny model of ONNXSessionTests: sum = x + y (float32 [3]) and doubled = ids + ids
(int64 [1, T]), with Add, an operator the reduced ONNX Runtime build has.

Usage: uv run --no-project --with onnx python make-tiny-model.py ios-app/VozKeyTests/Fixtures/tiny.onnx
"""

import sys

from onnx import TensorProto, helper, save

FLOAT, INT64 = TensorProto.FLOAT, TensorProto.INT64
graph = helper.make_graph(
    [helper.make_node("Add", ["x", "y"], ["sum"]), helper.make_node("Add", ["ids", "ids"], ["doubled"])],
    "tiny",
    [
        helper.make_tensor_value_info("x", FLOAT, [3]),
        helper.make_tensor_value_info("y", FLOAT, [3]),
        helper.make_tensor_value_info("ids", INT64, [1, "T"]),
    ],
    [helper.make_tensor_value_info("sum", FLOAT, [3]), helper.make_tensor_value_info("doubled", INT64, [1, "T"])],
)
save(helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)], ir_version=8), sys.argv[1])
