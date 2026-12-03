String khataErrorMessage(Object error) => error is StateError
    ? error.message.toString()
    : error is FormatException
    ? error.message
    : 'Record save nahi hua.';
