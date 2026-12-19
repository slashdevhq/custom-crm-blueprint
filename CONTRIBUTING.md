# Suggest a change

Corrections are welcome, especially from people who have lived with a CRM for a few years.

Open an issue with:

1. What should change
2. Why, with an example
3. For facts about a product, a link to the company's own **public** page

**Please don't post** real customer data, even with the names removed, or screenshots of a live CRM.

## Changing the code

The example uses only Python's standard library. Run the tests before you open a pull request:

```bash
python3 -m unittest discover -s example
```

If you change `example/make_data.py`, run it and commit the new demo files too.

If you change `schema/`, run the checks. You need Docker:

```bash
sh schema/check.sh
```
