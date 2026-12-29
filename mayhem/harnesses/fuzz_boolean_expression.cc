// plugins/behavior boolean expression parser: BooleanExpression::parse(), then both printers.
#include "mldb/plugins/behavior/boolean_expression.h"
#include <cstdint>
#include <cstddef>
#include <exception>
#include <string>

using namespace MLDB;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t * data, size_t size)
{
    std::string s((const char *)data, size);
    try {
        BoolExprPtr e = BooleanExpression::parse(s);
        if (e) {
            (void)e->print();
            (void)e->printSql();
        }
    } catch (const std::exception &) {
    }
    return 0;
}
